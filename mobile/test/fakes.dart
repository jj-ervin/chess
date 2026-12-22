import 'dart:convert';

import 'package:chess_coach/engine.dart';
import 'package:chess_coach/game.dart';
import 'package:chess_coach/storage.dart';

class MemoryStore implements GameStore {
  Map<String, dynamic>? snapshot;
  bool failWrites = false;
  @override
  Future<Map<String, dynamic>?> read() async => snapshot == null ? null
      : Map<String, dynamic>.from(jsonDecode(jsonEncode(snapshot)) as Map);
  @override
  Future<void> write(Map<String, dynamic> snapshot) async {
    if (failWrites) throw StateError('Could not save game');
    this.snapshot = Map<String, dynamic>.from(jsonDecode(jsonEncode(snapshot)) as Map);
  }
}

class FakeEngine implements ChessEngine {
  bool failReply = false;
  int searches = 0;
  Future<EngineResult> Function(ChessGame)? pending;
  @override
  Future<void> initialize() async {}
  @override
  Future<EngineResult> search(ChessGame game, {required bool coaching, required int skill}) async {
    searches++;
    if (pending != null) return pending!(game);
    if (failReply && !coaching) throw StateError('Engine unavailable');
    final moves = game.legalMoves.map(moveUci).toList();
    final best = moves.contains('e7e5') ? 'e7e5' : moves.first;
    return EngineResult(best, [
      for (var i = 0; i < (moves.length > 1 && coaching ? 2 : 1); i++)
        EngineLine(rank: i + 1, depth: 12, moves: [moves[i]], centipawns: 20 - i * 10),
    ]);
  }
  @override
  Future<void> close() async {}
}
