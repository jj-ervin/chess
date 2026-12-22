import 'package:chess/chess.dart' as chess;

const pieceNames = {
  'p': 'pawn', 'n': 'knight', 'b': 'bishop',
  'r': 'rook', 'q': 'queen', 'k': 'king',
};

Map<String, String> uciMove(String text) {
  if (!RegExp(r'^[a-h][1-8][a-h][1-8][qrbn]?$').hasMatch(text)) {
    throw FormatException('Invalid engine move: $text');
  }
  return {
    'from': text.substring(0, 2), 'to': text.substring(2, 4),
    if (text.length == 5) 'promotion': text[4],
  };
}

String moveUci(Map move) =>
    '${move['from']}${move['to']}${move['promotion'] ?? ''}';

List<Map<String, dynamic>> legalMoveDetails(chess.Chess board) => [
  for (final move in board.generate_moves()) {
    'from': move.fromAlgebraic, 'to': move.toAlgebraic,
    'san': board.move_to_san(move),
    'captured': move.captured?.name,
    if (move.promotion != null) 'promotion': move.promotion!.name,
    'flags': chess.Chess.BITS.entries.where((flag) => (move.flags & flag.value) != 0)
        .map((flag) => chess.Chess.FLAGS[flag.key]!).join(),
  },
];

class ChessGame {
  final String startFen;
  late final chess.Chess board;
  final List<String> _moves = [];

  ChessGame({this.startFen = chess.Chess.DEFAULT_POSITION}) {
    if (chess.Chess.validate_fen(startFen)['valid'] != true) {
      throw const FormatException('Invalid saved starting position');
    }
    board = chess.Chess.fromFEN(startFen);
    board.header.addAll({'Event': 'Chess Coach', 'White': 'You', 'Black': 'Stockfish', 'Result': '*'});
  }

  factory ChessGame.fromJson(Map<String, dynamic> json) {
    final game = ChessGame(startFen: json['startFen'] as String);
    for (final move in (json['moves'] as List).cast<String>()) {
      game.play(move);
    }
    return game;
  }

  List<String> get moves => List.unmodifiable(_moves);
  List<String> get san => board.getHistory().cast<String>();
  bool get whiteToMove => board.turn == chess.Color.WHITE;
  List<Map<String, dynamic>> get legalMoves => legalMoveDetails(board);

  String get result {
    if (board.in_checkmate) return whiteToMove ? '0-1' : '1-0';
    if (board.in_draw) return '1/2-1/2';
    return '*';
  }

  void play(String move) {
    if (board.game_over || !board.move(uciMove(move))) {
      throw StateError('The move $move is illegal in this position');
    }
    _moves.add(move);
    board.header['Result'] = result;
  }

  void undoTurn() {
    if (_moves.isEmpty) return;
    board.undo();
    _moves.removeLast();
    if (!whiteToMove && _moves.isNotEmpty) {
      board.undo();
      _moves.removeLast();
    }
    board.header['Result'] = result;
  }

  Map<String, dynamic> toJson() => {'startFen': startFen, 'moves': _moves.toList()};
  String get enginePosition => 'position fen $startFen${_moves.isEmpty ? '' : ' moves ${_moves.join(' ')}'}';
}

/// Geometric attacks include pinned pieces, as in the chess definition of attack.
List<String> attackers(chess.Chess board, String target, chess.Color side) {
  final result = <String>[];
  final tx = target.codeUnitAt(0) - 97;
  final ty = int.parse(target[1]);
  for (final square in chess.Chess.SQUARES.keys.cast<String>()) {
    final piece = board.get(square);
    if (piece == null || piece.color != side) continue;
    final x = square.codeUnitAt(0) - 97;
    final y = int.parse(square[1]);
    final dx = tx - x;
    final dy = ty - y;
    if (dx == 0 && dy == 0) continue;
    final type = piece.type.name;
    var reaches = switch (type) {
      'p' => dx.abs() == 1 && dy == (side == chess.Color.WHITE ? 1 : -1),
      'n' => dx.abs() * dy.abs() == 2,
      'k' => dx.abs() <= 1 && dy.abs() <= 1,
      'b' => dx.abs() == dy.abs(),
      'r' => dx == 0 || dy == 0,
      'q' => dx == 0 || dy == 0 || dx.abs() == dy.abs(),
      _ => false,
    };
    if (reaches && const ['b', 'r', 'q'].contains(type)) {
      var cx = x + dx.sign;
      var cy = y + dy.sign;
      while (cx != tx || cy != ty) {
        if (board.get('${String.fromCharCode(97 + cx)}$cy') != null) {
          reaches = false;
          break;
        }
        cx += dx.sign;
        cy += dy.sign;
      }
    }
    if (reaches) result.add('${pieceNames[type]} on $square');
  }
  return result;
}

List<String> positionWarnings(chess.Chess board) {
  final warnings = <String>[];
  if (board.in_check) warnings.add('You are in check. Your next move must answer it.');
  for (final type in const ['q', 'r', 'n', 'b', 'p']) {
    for (final square in chess.Chess.SQUARES.keys.cast<String>()) {
      final piece = board.get(square);
      if (piece?.color != chess.Color.WHITE || piece?.type.name != type) continue;
      final enemy = attackers(board, square, chess.Color.BLACK);
      if (enemy.isNotEmpty) {
        warnings.add('Black ${enemy.join(' and ')} attacks your ${pieceNames[type]} on $square.');
      }
    }
  }
  return warnings;
}
