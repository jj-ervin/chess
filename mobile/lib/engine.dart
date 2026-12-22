import 'dart:async';

import 'package:stockfish_flutter_plus/stockfish_flutter_plus.dart';

import 'game.dart';

class EngineLine {
  final int rank;
  final int depth;
  final int? centipawns;
  final int? mate;
  final List<String> moves;

  const EngineLine({required this.rank, required this.depth,
    required this.moves, this.centipawns, this.mate});

  static EngineLine? parse(String line) {
    final tokens = line.trim().split(RegExp(r'\s+'));
    if (tokens.first != 'info' || !tokens.contains('pv') ||
        !tokens.contains('score') || tokens.contains('lowerbound') ||
        tokens.contains('upperbound')) return null;
    int? value(String key) {
      final index = tokens.indexOf(key);
      return index < 0 || index + 1 >= tokens.length ? null : int.tryParse(tokens[index + 1]);
    }
    return EngineLine(rank: value('multipv') ?? 1, depth: value('depth') ?? 0,
      centipawns: value('cp'), mate: value('mate'),
      moves: tokens.sublist(tokens.indexOf('pv') + 1));
  }

  String get evaluation {
    if (mate != null) return 'Mate in ${mate!.abs()} for ${mate! > 0 ? 'White' : 'Black'}';
    if (centipawns == null) return 'Evaluation unavailable';
    final score = centipawns! / 100;
    return '${score >= 0 ? '+' : ''}${score.toStringAsFixed(2)} pawns for White';
  }
}

class EngineResult {
  final String bestMove;
  final List<EngineLine> lines;
  const EngineResult(this.bestMove, this.lines);
}

abstract interface class ChessEngine {
  Future<void> initialize();
  Future<EngineResult> search(ChessGame game, {required bool coaching, required int skill});
  Future<void> close();
}

class NativeChessEngine implements ChessEngine {
  Stockfish? _engine;
  StreamSubscription<String>? _subscription;
  Completer<String>? _bestMove;
  final Map<int, Map<int, EngineLine>> _lines = {};
  bool _closed = false;
  bool _searching = false;

  @override
  Future<void> initialize() async {
    if (_closed) throw StateError('The engine has stopped. Reopen the app.');
    if (_engine != null) return;
    final engine = Stockfish();
    _engine = engine;
    final ready = Completer<void>();
    void stateChanged() {
      if (ready.isCompleted) return;
      if (engine.state.value == StockfishState.ready) ready.complete();
      if (engine.state.value == StockfishState.error || engine.state.value == StockfishState.disposed) {
        ready.completeError(StateError('Stockfish could not start. Reopen the app to retry.'));
      }
    }
    engine.state.addListener(stateChanged);
    stateChanged();
    try {
      await ready.future.timeout(const Duration(seconds: 20));
    } finally {
      engine.state.removeListener(stateChanged);
    }
    if (_closed) {
      engine.dispose();
      throw StateError('The engine was closed');
    }
    _subscription = engine.stdout.listen((line) {
      final candidate = EngineLine.parse(line);
      if (candidate != null && _searching) {
        (_lines[candidate.depth] ??= {})[candidate.rank] = candidate;
      }
      if (line.startsWith('bestmove ') && _bestMove?.isCompleted == false) {
        _bestMove!.complete(line.split(' ')[1]);
      }
    }, onDone: () {
      if (_bestMove?.isCompleted == false) {
        _bestMove!.completeError(StateError('Stockfish stopped. Reopen the app to retry.'));
      }
    });
    await _command('uci', 'uciok');
    engine.stdin = 'setoption name Threads value 1';
    engine.stdin = 'setoption name Hash value 32';
    await _command('isready', 'readyok');
  }

  Future<void> _command(String command, String response) async {
    final result = _engine!.stdout.firstWhere((line) => line.trim() == response)
        .timeout(const Duration(seconds: 10));
    _engine!.stdin = command;
    await result;
  }

  @override
  Future<EngineResult> search(ChessGame game, {required bool coaching, required int skill}) async {
    if (_closed || _engine == null) throw StateError('Stockfish is unavailable. Reopen the app.');
    if (_searching) throw StateError('An engine search is already running');
    _searching = true;
    _lines.clear();
    final complete = Completer<String>();
    _bestMove = complete;
    try {
      _engine!.stdin = 'setoption name Skill Level value ${coaching ? 20 : skill}';
      _engine!.stdin = 'setoption name MultiPV value ${coaching ? 2 : 1}';
      await _command('isready', 'readyok');
      _engine!.stdin = game.enginePosition;
      _engine!.stdin = coaching ? 'go depth 16 movetime 1800' : 'go movetime 600';
      final best = await complete.future.timeout(const Duration(seconds: 15), onTimeout: () async {
        _engine!.stdin = 'stop';
        try {
          return await complete.future.timeout(const Duration(seconds: 5));
        } on TimeoutException {
          await close();
          throw StateError('The engine timed out. Reopen the app to retry.');
        }
      });
      final expected = coaching && game.legalMoves.length > 1 ? 2 : 1;
      final completeDepths = _lines.entries.where((entry) =>
          entry.value.containsKey(1) && entry.value.length >= expected).map((e) => e.key).toList()..sort();
      final lines = completeDepths.isEmpty ? <EngineLine>[]
          : _lines[completeDepths.last]!.values.toList()..sort((a, b) => a.rank.compareTo(b.rank));
      return EngineResult(best, lines);
    } finally {
      _searching = false;
      _bestMove = null;
    }
  }

  @override
  Future<void> close() async {
    _closed = true;
    if (_bestMove?.isCompleted == false) {
      _bestMove!.completeError(StateError('The engine was closed'));
    }
    if (_engine?.state.value == StockfishState.ready) _engine!.dispose();
    await _subscription?.cancel();
  }
}
