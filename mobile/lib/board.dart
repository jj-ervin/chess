import 'package:chess/chess.dart' as chess;
import 'package:flutter/material.dart';

import 'coaching.dart';
import 'game.dart';

class ChessBoard extends StatelessWidget {
  final chess.Chess position;
  final String? selected;
  final Set<String> destinations;
  final CoachingPlan? plan;
  final bool enabled;
  final ValueChanged<String> onSquare;

  const ChessBoard({super.key, required this.position, required this.selected,
    required this.destinations, required this.plan, required this.enabled,
    required this.onSquare});

  static const _glyphs = {
    'K': '♔', 'Q': '♕', 'R': '♖', 'B': '♗', 'N': '♘', 'P': '♙',
    'k': '♚', 'q': '♛', 'r': '♜', 'b': '♝', 'n': '♞', 'p': '♟',
  };

  @override
  Widget build(BuildContext context) {
    final first = plan?.steps.first.uci;
    final reply = plan != null && plan!.steps.length > 1 ? plan!.steps[1].uci : null;
    return AspectRatio(
      aspectRatio: 1,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: LayoutBuilder(builder: (context, constraints) {
          final size = constraints.maxWidth / 8;
          return GridView.builder(
            padding: EdgeInsets.zero, physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 8),
            itemCount: 64,
            itemBuilder: (context, index) {
              final file = index % 8;
              final rank = 8 - index ~/ 8;
              final square = '${String.fromCharCode(97 + file)}$rank';
              final piece = position.get(square);
              final white = piece?.color == chess.Color.WHITE;
              final symbol = piece == null ? '' : (white ? piece.type.name.toUpperCase() : piece.type.name);
              final moveSquare = first != null && (first.startsWith(square) || first.substring(2, 4) == square);
              final replySquare = reply != null && (reply.startsWith(square) || reply.substring(2, 4) == square);
              final target = destinations.contains(square);
              return Semantics(
                label: '$square ${piece == null ? 'empty' : '${white ? 'White' : 'Black'} ${pieceNames[piece.type.name]}'}',
                button: true, enabled: enabled, selected: selected == square,
                child: Material(
                  color: (file + rank).isOdd ? const Color(0xffe9e2cf) : const Color(0xff87a99c),
                  child: InkWell(
                    key: ValueKey('square-$square'),
                    onTap: enabled ? () => onSquare(square) : null,
                    child: Stack(alignment: Alignment.center, children: [
                      if (moveSquare) Positioned.fill(child: Container(
                        decoration: BoxDecoration(border: Border.all(color: const Color(0xff1762cc), width: 4)),
                      )),
                      if (replySquare) Positioned.fill(child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: Container(decoration: BoxDecoration(border: Border.all(color: const Color(0xffa52b46), width: 2))),
                      )),
                      if (selected == square) Positioned.fill(child: Container(
                        decoration: BoxDecoration(border: Border.all(color: const Color(0xffaa6500), width: 4)),
                      )),
                      if (target) Container(width: piece == null ? size * .24 : size * .88,
                        height: piece == null ? size * .24 : size * .88,
                        decoration: BoxDecoration(shape: BoxShape.circle,
                          color: piece == null ? const Color(0x99406358) : null,
                          border: piece == null ? null : Border.all(color: const Color(0xff406358), width: 3))),
                      ExcludeSemantics(child: FittedBox(child: Text(_glyphs[symbol] ?? '',
                        style: TextStyle(fontSize: size * .78, height: 1.15,
                          color: white ? const Color(0xfffffff5) : const Color(0xff15251e),
                          shadows: [Shadow(color: white ? Colors.black : Colors.white, blurRadius: 2)])))),
                      if (file == 0) Positioned(top: 2, left: 3,
                        child: ExcludeSemantics(child: Text('$rank', style: const TextStyle(fontSize: 11, color: Color(0xff19362a))))),
                      if (rank == 1) Positioned(bottom: 1, right: 3,
                        child: ExcludeSemantics(child: Text(String.fromCharCode(97 + file), style: const TextStyle(fontSize: 11, color: Color(0xff19362a))))),
                    ]),
                  ),
                ),
              );
            },
          );
        }),
      ),
    );
  }
}
