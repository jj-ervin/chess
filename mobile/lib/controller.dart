import 'dart:async';

import 'package:flutter/foundation.dart';

import 'coaching.dart';
import 'engine.dart';
import 'game.dart';
import 'storage.dart';

class GameController extends ChangeNotifier {
  final ChessEngine engine;
  final GameStore store;
  ChessGame game = ChessGame();
  List<Map<String, dynamic>> archives = [];
  List<CoachingPlan> plans = [];
  List<String> warnings = [];
  int selectedPlan = 0;
  int skill = 5;
  bool autoCoach = false;
  bool busy = false;
  bool ready = false;
  bool restoreFailed = false;
  String status = 'Starting Stockfish…';
  String? error;
  bool _disposed = false;

  GameController({required this.engine, required this.store});

  bool get canPlay => ready && !busy && !restoreFailed && game.whiteToMove && !game.board.game_over;
  CoachingPlan? get activePlan => plans.isEmpty ? null : plans[selectedPlan];

  String chatPacket() {
    final packet = StringBuffer()
      ..writeln('Coach me on this chess game. I play White against Stockfish.')
      ..writeln('Current FEN: ${game.board.fen}')
      ..writeln('Moves in UCI notation: ${game.moves.join(' ')}')
      ..writeln('PGN:\n${game.board.pgn()}');
    final currentPlans = plans.where((plan) => plan.fen == game.board.fen).toList();
    if (currentPlans.isEmpty) {
      packet.writeln('No engine analysis is included for this position.');
    } else {
      packet.writeln('Stockfish lines checked for this exact position. Evaluations use White’s perspective.');
      for (final plan in currentPlans) {
        packet.writeln('Candidate ${plan.engineLine.rank}: ${plan.engineLine.moves.join(' ')}. '
          '${plan.engineLine.evaluation}. Depth ${plan.engineLine.depth}.');
      }
      for (final warning in warnings) {
        packet.writeln(warning);
      }
    }
    packet.writeln('Explain strategic choices and expected replies in plain language. '
      'Ask for fresh engine output before recommending an unverified tactical line. '
      'Do not make a move for me.');
    return packet.toString();
  }

  Future<void> initialize() async {
    await _run(() async {
      try {
        final saved = await store.read();
        if (saved != null) {
          if (saved['version'] != 1) throw const FormatException('Unsupported save version');
          final restored = ChessGame.fromJson(Map<String, dynamic>.from(saved['current'] as Map));
          final restoredArchives = (saved['archives'] as List).map((item) =>
              Map<String, dynamic>.from(item as Map)).toList();
          final restoredSkill = saved['skill'] as int;
          if (!const [2, 5, 10, 20].contains(restoredSkill)) {
            throw const FormatException('Invalid saved difficulty');
          }
          game = restored;
          archives = restoredArchives;
          skill = restoredSkill;
          autoCoach = saved['autoCoach'] as bool;
        }
      } catch (_) {
        restoreFailed = true;
        error = 'Could not restore the saved game. Start a new game to continue.';
      }
      await engine.initialize();
      if (_disposed) return;
      ready = true;
      if (!restoreFailed && !game.whiteToMove && !game.board.game_over) {
        await _reply();
        if (autoCoach && !game.board.game_over) await _coach();
      }
    });
  }

  Future<void> _save() => store.write({
    'version': 1, 'current': game.toJson(), 'archives': archives,
    'skill': skill, 'autoCoach': autoCoach,
  });

  Future<void> _run(Future<void> Function() work) async {
    if (busy || _disposed) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await work();
    } catch (failure) {
      error = failure.toString().replaceFirst(RegExp(r'^(Bad state: |Exception: )'), '');
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _clearPlans() {
    plans = [];
    warnings = [];
    selectedPlan = 0;
  }

  Future<void> play(String uci) async {
    if (!canPlay) return;
    await _run(() async {
      _clearPlans();
      game.play(uci);
      status = 'Stockfish is thinking…';
      notifyListeners();
      // Save the White move before searching so an interrupted turn can resume.
      await _save();
      if (!game.board.game_over) await _reply();
      if (autoCoach && !game.board.game_over) await _coach();
    });
  }

  Future<void> _reply() async {
    status = 'Stockfish is thinking…';
    if (!_disposed) notifyListeners();
    final fen = game.board.fen;
    final reply = await engine.search(game, coaching: false, skill: skill);
    if (_disposed || game.board.fen != fen) return;
    game.play(reply.bestMove);
    await _save();
  }

  Future<void> retryReply() async {
    if (!ready || game.whiteToMove || game.board.game_over || restoreFailed) return;
    await _run(() async {
      await _save();
      await _reply();
      if (autoCoach && !game.board.game_over) await _coach();
    });
  }

  Future<void> coach() async {
    if (!canPlay) return;
    await _run(_coach);
  }

  Future<void> _coach() async {
    status = 'Checking your plans…';
    if (!_disposed) notifyListeners();
    final fen = game.board.fen;
    final result = await engine.search(game, coaching: true, skill: 20);
    if (_disposed || game.board.fen != fen) return;
    final checked = result.lines.map((line) => CoachingPlan.fromLine(game.board, line)).toList();
    if (checked.isEmpty) throw StateError('No complete engine line returned. Try checking plans again.');
    plans = checked;
    warnings = positionWarnings(game.board);
    selectedPlan = 0;
  }

  void highlightPlan(int index) {
    if (index < 0 || index >= plans.length) return;
    selectedPlan = index;
    notifyListeners();
  }

  Future<void> undo() async {
    if (game.moves.isEmpty || restoreFailed) return;
    await _run(() async {
      _clearPlans();
      game.undoTurn();
      await _save();
    });
  }

  Future<void> newGame() async {
    await _run(() async {
      if (!restoreFailed && game.moves.isNotEmpty) {
        archives.add({...game.toJson(), 'savedAt': DateTime.now().toUtc().toIso8601String()});
        if (archives.length > 50) archives = archives.sublist(archives.length - 50);
      }
      game = ChessGame();
      _clearPlans();
      restoreFailed = false;
      await _save();
    });
  }

  Future<void> changeSettings({int? difficulty, bool? automatic}) async {
    if (restoreFailed || (difficulty != null && !const [2, 5, 10, 20].contains(difficulty))) return;
    await _run(() async {
      skill = difficulty ?? skill;
      autoCoach = automatic ?? autoCoach;
      await _save();
    });
  }

  Future<void> restoreArchive(int index) async {
    if (restoreFailed || index < 0 || index >= archives.length) return;
    await _run(() async {
      final restored = ChessGame.fromJson(archives[index]);
      if (game.moves.isNotEmpty) {
        archives.add({...game.toJson(), 'savedAt': DateTime.now().toUtc().toIso8601String()});
        if (archives.length > 50) archives.removeAt(0);
      }
      game = restored;
      _clearPlans();
      await _save();
      if (ready && !game.whiteToMove && !game.board.game_over) await _reply();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(engine.close());
    super.dispose();
  }
}
