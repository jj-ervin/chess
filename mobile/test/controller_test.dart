import 'dart:async';

import 'package:chess_coach/controller.dart';
import 'package:chess_coach/engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:chess_coach/storage.dart';

import 'fakes.dart';

void main() {
  test('an interrupted Black turn persists and resumes on launch', () async {
    final store = MemoryStore();
    final failed = GameController(engine: FakeEngine()..failReply = true, store: store);
    await failed.initialize();
    await failed.play('e2e4');
    expect(failed.game.moves, ['e2e4']);
    expect(failed.error, contains('Engine unavailable'));
    expect((store.snapshot!['current'] as Map)['moves'], ['e2e4']);
    failed.dispose();
    final resumed = GameController(engine: FakeEngine(), store: store);
    await resumed.initialize();
    expect(resumed.game.moves, ['e2e4', 'e7e5']);
    expect(resumed.canPlay, isTrue);
    await resumed.undo();
    expect(resumed.game.moves, isEmpty);
    resumed.dispose();
  });

  test('coaching is read-only and clears on moves; settings and archives persist', () async {
    final store = MemoryStore();
    final controller = GameController(engine: FakeEngine(), store: store);
    await controller.initialize();
    await controller.coach();
    expect(controller.plans.length, 2);
    expect(controller.game.moves, isEmpty);
    await controller.play('e2e4');
    expect(controller.plans, isEmpty);
    await controller.changeSettings(difficulty: 10, automatic: true);
    await controller.newGame();
    expect(controller.archives.length, 1);
    await controller.restoreArchive(0);
    expect(controller.game.moves, ['e2e4', 'e7e5']);
    controller.dispose();
    final restored = GameController(engine: FakeEngine(), store: store);
    await restored.initialize();
    expect(restored.skill, 10);
    expect(restored.autoCoach, isTrue);
    expect(restored.game.moves, ['e2e4', 'e7e5']);
    restored.dispose();
  });

  test('input cannot race an engine search', () async {
    final engine = FakeEngine();
    final controller = GameController(engine: engine, store: MemoryStore());
    await controller.initialize();
    final complete = Completer<EngineResult>();
    engine.pending = (_) => complete.future;
    final play = controller.play('e2e4');
    await Future<void>.delayed(Duration.zero);
    expect(controller.busy, isTrue);
    await controller.play('d2d4');
    await controller.newGame();
    complete.complete(const EngineResult('e7e5', []));
    await play;
    expect(controller.game.moves, ['e2e4', 'e7e5']);
    expect(engine.searches, 1);
    controller.dispose();
  });

  test('corrupt saves require an explicit new game before replacement', () async {
    final store = MemoryStore()..snapshot = {'version': 99};
    final controller = GameController(engine: FakeEngine(), store: store);
    await controller.initialize();
    expect(controller.restoreFailed, isTrue);
    await controller.play('e2e4');
    expect(store.snapshot, {'version': 99});
    await controller.newGame();
    expect(controller.canPlay, isTrue);
    expect(store.snapshot!['version'], 1);
    controller.dispose();
  });

  test('device storage roundtrips a snapshot', () async {
    SharedPreferences.setMockInitialValues({});
    final store = LocalGameStore();
    final snapshot = {'version': 1, 'current': {'moves': ['e2e4']}};
    await store.write(snapshot);
    expect(await store.read(), snapshot);
  });

  test('a failed save pauses Black and allows a consistent retry', () async {
    final store = MemoryStore()..failWrites = true;
    final engine = FakeEngine();
    final controller = GameController(engine: engine, store: store);
    await controller.initialize();
    await controller.play('e2e4');
    expect(engine.searches, 0);
    expect(controller.error, contains('Could not save'));
    store.failWrites = false;
    await controller.retryReply();
    expect(controller.game.moves, ['e2e4', 'e7e5']);
    expect((store.snapshot!['current'] as Map)['moves'], controller.game.moves);
    controller.dispose();
  });

  test('ChatGPT packet includes exact state and clears old engine lines', () async {
    final controller = GameController(engine: FakeEngine(), store: MemoryStore());
    await controller.initialize();
    await controller.coach();
    final packet = controller.chatPacket();
    expect(packet, contains(controller.game.board.fen));
    expect(packet, contains('Candidate 1:'));
    expect(packet, contains('Depth 12'));
    await controller.play('e2e4');
    expect(controller.chatPacket(), contains('e2e4 e7e5'));
    expect(controller.chatPacket(), isNot(contains('Candidate 1:')));
    expect(controller.chatPacket(), contains('No engine analysis is included'));
    controller.dispose();
  });
}
