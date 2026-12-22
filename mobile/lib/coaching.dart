import 'package:chess/chess.dart' as chess;

import 'engine.dart';
import 'game.dart';

class PlanStep {
  final String uci;
  final String san;
  const PlanStep(this.uci, this.san);
  String get route => '${uci.substring(0, 2)} → ${uci.substring(2, 4)}';
}

class CoachingPlan {
  final String fen;
  final String title;
  final String explanation;
  final String? caution;
  final EngineLine engineLine;
  final List<PlanStep> steps;

  const CoachingPlan({required this.fen, required this.title,
    required this.explanation, required this.caution,
    required this.engineLine, required this.steps});

  static CoachingPlan fromLine(chess.Chess current, EngineLine line) {
    if (line.moves.isEmpty) throw const FormatException('No coaching line returned');
    final board = chess.Chess.fromFEN(current.fen);
    final move = uciMove(line.moves.first);
    final legal = legalMoveDetails(board).firstWhere(
      (candidate) => moveUci(candidate) == line.moves.first,
      orElse: () => throw const FormatException('Stockfish returned an illegal coaching line'),
    );
    final piece = board.get(move['from']!)!;
    final type = piece.type.name;
    final flags = legal['flags'] as String;
    var title = 'Reposition your ${pieceNames[type]}';
    var explanation = 'Move your ${pieceNames[type]} from ${move['from']} to ${move['to']}.';
    if (flags.contains('k') || flags.contains('q')) {
      title = 'Castle';
      explanation = 'Move your king toward the corner and bring your rook toward the center.';
    } else if (move.containsKey('promotion')) {
      title = 'Promote your pawn';
      explanation += ' Promote to a ${pieceNames[move['promotion']]}.';
    } else if (legal['captured'] != null) {
      title = 'Capture the ${pieceNames[legal['captured']]}';
      explanation += flags.contains('e') ? ' This captures a pawn en passant.'
          : ' This captures the ${pieceNames[legal['captured']]} on ${move['to']}.';
    } else if ((type == 'n' || type == 'b') && move['from']![1] == '1') {
      title = 'Develop your ${pieceNames[type]}';
      explanation += ' Bring this piece off its starting rank so it can join the play.';
    } else if (type == 'p' && const ['d4', 'e4', 'd5', 'e5'].contains(move['to'])) {
      title = 'Occupy the center';
      explanation += ' Your pawn will occupy a central square.';
    }
    final steps = <PlanStep>[];
    String? caution;
    for (final uci in line.moves.take(4)) {
      final legal = legalMoveDetails(board).firstWhere(
        (candidate) => moveUci(candidate) == uci,
        orElse: () => throw const FormatException('Stockfish returned an illegal continuation'),
      );
      steps.add(PlanStep(uci, legal['san'] as String));
      if (!board.move(uciMove(uci))) throw const FormatException('Invalid continuation');
      if (steps.length == 1 && !board.game_over) {
        final enemies = attackers(board, move['to']!, chess.Color.BLACK);
        if (enemies.isNotEmpty) {
          caution = 'After this move, Black ${enemies.join(' and ')} attacks the piece on ${move['to']}. Check the continuation.';
        }
      }
    }
    return CoachingPlan(fen: current.fen, title: title, explanation: explanation,
      caution: caution, engineLine: line, steps: List.unmodifiable(steps));
  }
}
