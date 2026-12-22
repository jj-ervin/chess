import 'dart:async';

import 'package:chess/chess.dart' as chess;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'board.dart';
import 'coaching.dart';
import 'controller.dart';
import 'engine.dart';
import 'game.dart';
import 'storage.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['Chess Coach', 'Stockfish'], await rootBundle.loadString('LICENSE'));
  });
  runApp(const ChessCoachApp());
}

class ChessCoachApp extends StatefulWidget {
  final GameController? controller;
  const ChessCoachApp({super.key, this.controller});

  @override
  State<ChessCoachApp> createState() => _ChessCoachAppState();
}

class _ChessCoachAppState extends State<ChessCoachApp> {
  late final GameController controller;

  @override
  void initState() {
    super.initState();
    controller = widget.controller ?? GameController(engine: NativeChessEngine(), store: LocalGameStore());
    unawaited(controller.initialize());
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Chess Coach', debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark, useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff9acdb6), brightness: Brightness.dark),
      scaffoldBackgroundColor: const Color(0xff151e1b),
      textTheme: const TextTheme(bodyMedium: TextStyle(fontSize: 17), bodyLarge: TextStyle(fontSize: 18)),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
        minimumSize: const Size(48, 50), textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 50), textStyle: const TextStyle(fontSize: 17))),
    ),
    home: GameScreen(controller: controller),
  );
}

class GameScreen extends StatefulWidget {
  final GameController controller;
  const GameScreen({super.key, required this.controller});
  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  String? selected;
  String? selectedFen;
  GameController get c => widget.controller;

  Future<void> selectSquare(String square) async {
    if (!c.canPlay) return;
    final candidates = c.game.legalMoves.where((move) =>
        move['from'] == selected && move['to'] == square).toList();
    if (candidates.isNotEmpty) {
      final fen = c.game.board.fen;
      String? promotion;
      if (candidates.length > 1) {
        promotion = await showDialog<String>(context: context, builder: (context) => SimpleDialog(
          title: const Text('Promote your pawn'),
          children: ['q', 'r', 'b', 'n'].map((piece) => SimpleDialogOption(
            onPressed: () => Navigator.pop(context, piece),
            child: Padding(padding: const EdgeInsets.all(10), child: Text(pieceNames[piece]!, style: const TextStyle(fontSize: 20))),
          )).toList(),
        ));
        if (promotion == null) return;
      }
      if (!mounted || c.game.board.fen != fen) return;
      final move = candidates.firstWhere((m) => promotion == null || m['promotion'] == promotion);
      setState(() => selected = null);
      await c.play(moveUci(move));
      return;
    }
    final piece = c.game.board.get(square);
    setState(() {
      selected = piece?.color == chess.Color.WHITE && selected != square ? square : null;
      selectedFen = c.game.board.fen;
    });
  }

  Future<void> newGame() async {
    if (c.game.moves.isNotEmpty || c.restoreFailed) {
      final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('Start a new game?'),
        content: Text(c.restoreFailed ? 'The unreadable current save will be replaced.' : 'This game will be kept in Saved games.'),
        actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep playing')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('New game'))],
      ));
      if (confirmed != true) return;
    }
    await c.newGame();
  }

  Future<void> about() async {
    final notices = await rootBundle.loadString('THIRD_PARTY_NOTICES.md');
    if (!mounted) return;
    showAboutDialog(context: context, applicationName: 'Chess Coach', applicationVersion: '0.1.0',
      applicationLegalese: 'GPL-3.0-or-later', children: [
        const Text('Stockfish checks moves on your phone. Coaching explains board facts and short engine lines. Expected replies can change with deeper analysis.'),
        const SizedBox(height: 12), Text(notices),
        TextButton(onPressed: () async {
          await Clipboard.setData(const ClipboardData(text: 'https://github.com/jj-ervin/chess/tree/main/mobile'));
        }, child: const Text('Copy source code link')),
      ]);
  }

  Future<void> copyForChatGPT() async {
    if (c.plans.isEmpty && c.canPlay) await c.coach();
    if (!mounted) return;
    await Clipboard.setData(ClipboardData(text: c.chatPacket()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('Game data copied. Paste it into ChatGPT.'),
    ));
  }

  void savedGames() {
    showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (context) => SafeArea(
      child: DraggableScrollableSheet(expand: false, initialChildSize: .6,
        builder: (context, scroll) => ListView(controller: scroll, padding: const EdgeInsets.all(20), children: [
          Text('Saved games', style: Theme.of(context).textTheme.headlineSmall),
          if (c.archives.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 20),
            child: Text('Your current game saves automatically. Past games appear here when you start a new one.')),
          for (var index = c.archives.length - 1; index >= 0; index--) ListTile(
            title: Text('Game ${index + 1}'),
            subtitle: Text('${(c.archives[index]['moves'] as List).length} half-moves · ${c.archives[index]['savedAt'] ?? ''}'),
            trailing: const Icon(Icons.play_arrow),
            onTap: () { Navigator.pop(context); unawaited(c.restoreArchive(index)); },
          ),
        ]),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: c, builder: (context, _) {
    if (selectedFen != c.game.board.fen) selected = null;
    final moves = c.game.san;
    final destinations = c.game.legalMoves.where((move) => move['from'] == selected)
        .map((move) => move['to'] as String).toSet();
    final turn = c.busy ? c.status
        : !c.ready ? 'Stockfish unavailable · reopen the app to retry'
        : c.game.board.game_over ? 'Game over · ${c.game.result}'
        : c.game.whiteToMove ? 'Your turn · White' : 'Black’s turn';
    return Scaffold(
      appBar: AppBar(title: const Text('Chess Coach'), actions: [
        IconButton(tooltip: 'About and licenses', onPressed: about, icon: const Icon(Icons.info_outline)),
      ]),
      body: SafeArea(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 28), children: [
          Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(turn,
            style: Theme.of(context).textTheme.titleLarge, semanticsLabel: turn)),
          ChessBoard(position: c.game.board, selected: selected, destinations: destinations,
            plan: c.activePlan, enabled: c.canPlay, onSquare: (square) => unawaited(selectSquare(square))),
          if (c.busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
          if (c.error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Semantics(
            liveRegion: true, child: Text(c.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)))),
          if (c.ready && !c.game.whiteToMove && !c.busy && !c.game.board.game_over && !c.restoreFailed)
            Padding(padding: const EdgeInsets.only(top: 12), child: FilledButton(
              onPressed: c.retryReply, child: const Text('Retry Black’s reply'))),
          const SizedBox(height: 16),
          FilledButton.icon(onPressed: c.canPlay ? c.coach : null,
            icon: const Icon(Icons.lightbulb_outline), label: const Text('What’s my plan?')),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 10, children: [
            OutlinedButton.icon(onPressed: !c.busy && !c.restoreFailed && c.game.moves.isNotEmpty ? c.undo : null,
              icon: const Icon(Icons.undo), label: const Text('Undo turn')),
            OutlinedButton.icon(onPressed: c.busy ? null : newGame,
              icon: const Icon(Icons.add), label: const Text('New game')),
          ]),
          if (c.activePlan != null) ...[
            const SizedBox(height: 16),
            const Text('Blue outlines show your move. Red outlines show the expected reply.'),
          ],
          if (c.warnings.isNotEmpty) Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Check these threats', style: Theme.of(context).textTheme.titleMedium),
              for (final warning in c.warnings) Padding(padding: const EdgeInsets.only(top: 8), child: Text(warning)),
              const SizedBox(height: 8), const Text('Attacked pieces can be defended. Use the engine continuation to assess a capture.'),
            ],
          ))),
          for (var index = 0; index < c.plans.length; index++) PlanCard(plan: c.plans[index],
            selected: c.selectedPlan == index, onSelect: () => c.highlightPlan(index)),
          TextButton.icon(onPressed: c.busy || c.restoreFailed ? null : copyForChatGPT,
            icon: const Icon(Icons.copy), label: const Text('Copy for ChatGPT')),
          const SizedBox(height: 20),
          DropdownButtonFormField<int>(key: ValueKey('skill-${c.skill}'), initialValue: c.skill,
            decoration: const InputDecoration(labelText: 'Opponent strength', border: OutlineInputBorder()),
            items: const [DropdownMenuItem(value: 2, child: Text('Beginner')),
              DropdownMenuItem(value: 5, child: Text('Casual')),
              DropdownMenuItem(value: 10, child: Text('Challenging')),
              DropdownMenuItem(value: 20, child: Text('Strong'))],
            onChanged: c.busy || c.restoreFailed ? null : (value) => c.changeSettings(difficulty: value)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Show plans after each turn'),
            value: c.autoCoach, onChanged: c.busy || c.restoreFailed ? null : (value) => c.changeSettings(automatic: value)),
          ExpansionTile(tilePadding: EdgeInsets.zero, title: const Text('Moves'), children: [
            Align(alignment: Alignment.centerLeft, child: SelectableText(moves.isEmpty ? 'Select a White piece to begin.'
              : List.generate(moves.length, (i) => i.isEven ? '${i ~/ 2 + 1}. ${moves[i]}' : moves[i]).join(' '))),
            TextButton.icon(onPressed: () => Clipboard.setData(ClipboardData(text: c.game.board.pgn())),
              icon: const Icon(Icons.copy), label: const Text('Copy PGN')),
          ]),
          TextButton.icon(onPressed: c.busy || c.restoreFailed ? null : savedGames,
            icon: const Icon(Icons.history), label: const Text('Saved games')),
        ]),
      ))),
    );
  });
}

class PlanCard extends StatelessWidget {
  final CoachingPlan plan;
  final bool selected;
  final VoidCallback onSelect;
  const PlanCard({super.key, required this.plan, required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final reply = plan.steps.length > 1 ? plan.steps[1] : null;
    final next = plan.steps.length > 2 ? plan.steps[2] : null;
    return Card(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: selected ? const Color(0xff80aff5) : Colors.transparent, width: 2)),
      margin: const EdgeInsets.only(top: 14),
      child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${plan.steps.first.san} · ${plan.title}', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 10), Text(plan.explanation),
        if (plan.caution != null) ...[const SizedBox(height: 10), Text(plan.caution!)],
        if (reply != null) ...[const SizedBox(height: 12), Text('Expected reply · ${reply.san} (${reply.route})')],
        if (next != null) ...[const SizedBox(height: 10), Text('If Black follows that line, consider ${next.san} (${next.route}).')],
        const SizedBox(height: 12), Text('${plan.engineLine.evaluation} · depth ${plan.engineLine.depth}',
          style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 12), OutlinedButton(onPressed: onSelect,
          child: Text(selected ? 'Highlighted on board' : 'Highlight this plan')),
      ])),
    );
  }
}
