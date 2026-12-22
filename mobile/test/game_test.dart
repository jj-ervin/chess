import 'package:chess_coach/game.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('legal moves, castling, en passant and promotions use the rules library', () {
    final castle = ChessGame(startFen: 'r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1');
    castle.play('e1g1');
    expect(castle.board.get('f1')?.type.name, 'r');
    castle.play('e8c8');
    castle.undoTurn();
    expect(castle.moves, isEmpty);
    expect(castle.board.fen, castle.startFen);
    final ep = ChessGame();
    for (final move in ['e2e4', 'a7a6', 'e4e5', 'd7d5', 'e5d6']) {
      ep.play(move);
    }
    expect(ep.board.get('d5'), isNull);
    expect(ep.board.get('d6')?.type.name, 'p');
    for (final promotion in ['q', 'r', 'b', 'n']) {
      final game = ChessGame(startFen: '7k/P7/8/8/8/8/8/7K w - - 0 1');
      expect(game.legalMoves.where((move) => move['from'] == 'a7').map(moveUci),
        containsAll(['a7a8q', 'a7a8r', 'a7a8b', 'a7a8n']));
      game.play('a7a8$promotion');
      expect(game.board.get('a8')?.type.name, promotion);
    }
  });

  test('terminal White move undo removes one move', () {
    final game = ChessGame(startFen: '7k/5K2/6Q1/8/8/8/8/8 w - - 0 1');
    game.play('g6g7');
    expect(game.board.in_checkmate, isTrue);
    expect(game.board.pgn(), contains('1-0'));
    game.undoTurn();
    expect(game.moves, isEmpty);
    expect(game.board.fen, game.startFen);
  });

  test('repetition survives save and restore with complete UCI history', () {
    final game = ChessGame();
    for (var i = 0; i < 2; i++) {
      for (final move in ['g1f3', 'g8f6', 'f3g1', 'f6g8']) {
        game.play(move);
      }
    }
    final restored = ChessGame.fromJson(game.toJson());
    expect(restored.board.in_threefold_repetition, isTrue);
    expect(restored.enginePosition, contains('moves ${game.moves.join(' ')}'));
    expect(restored.san, game.san);
  });

  test('illegal or malformed moves preserve the position', () {
    final game = ChessGame();
    expect(() => game.play('e2e5'), throwsStateError);
    expect(() => game.play('e2e4\nquit'), throwsFormatException);
    expect(game.moves, isEmpty);
    expect(game.board.fen, game.startFen);
  });
}
