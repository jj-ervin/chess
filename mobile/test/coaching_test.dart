import 'package:chess_coach/coaching.dart';
import 'package:chess_coach/engine.dart';
import 'package:chess_coach/game.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parse MultiPV scores, mates, depth and bounded output', () {
    final line = EngineLine.parse('info depth 13 multipv 2 score cp -60 nodes 1000 pv g1f3 d7d5');
    expect(line?.rank, 2);
    expect(line?.depth, 13);
    expect(line?.evaluation, '-0.60 pawns for White');
    expect(line?.moves, ['g1f3', 'd7d5']);
    expect(EngineLine.parse('info depth 10 score cp 40 lowerbound pv e2e4'), isNull);
    expect(EngineLine.parse('bestmove e2e4'), isNull);
    expect(EngineLine.parse('info depth 15 score mate -3 pv e2e4')?.evaluation, 'Mate in 3 for Black');
  });

  test('g4 d5 exposes the bishop attack and validates the full coaching line', () {
    final game = ChessGame()..play('g2g4')..play('d7d5');
    expect(positionWarnings(game.board), contains('Black bishop on c8 attacks your pawn on g4.'));
    final fen = game.board.fen;
    final plan = CoachingPlan.fromLine(game.board, const EngineLine(rank: 1, depth: 12,
      moves: ['f1g2', 'c8g4', 'c2c4'], centipawns: -70));
    expect(plan.steps.map((s) => s.san), ['Bg2', 'Bxg4', 'c4']);
    expect(game.board.fen, fen);
    expect(plan.fen, fen);
    expect(() => CoachingPlan.fromLine(game.board, const EngineLine(rank: 1, depth: 12,
      moves: ['f1g2', 'e7e4'])), throwsFormatException);
  });

  test('warn when a suggested piece moves onto a pawn attack', () {
    final game = ChessGame(startFen: '7k/8/8/3p4/8/8/8/2Q4K w - - 0 1');
    final plan = CoachingPlan.fromLine(game.board, const EngineLine(rank: 1, depth: 12,
      moves: ['c1c4', 'd5c4'], centipawns: -100));
    expect(plan.caution, contains('pawn on d5 attacks the piece on c4'));
  });
}
