"""Analyze a chess position with the local Stockfish engine."""

import argparse
import os
from pathlib import Path
import shutil
import sys

import chess
import chess.engine
import chess.pgn


DEFAULT_ENGINE = Path(
    r"C:\Users\Jess\Downloads\stockfish-windows-arm64-universal\stockfish"
    r"\stockfish-windows-arm64-universal.exe"
)


def engine_path(override: str | None) -> str:
    if override:
        if Path(override).is_file():
            return override
        raise FileNotFoundError(f"Stockfish executable does not exist: {override}")
    candidates = (
        os.environ.get("STOCKFISH_EXECUTABLE"),
        shutil.which("stockfish-windows-arm64-universal.exe"),
        str(DEFAULT_ENGINE),
    )
    for candidate in candidates:
        if candidate and Path(candidate).is_file():
            return candidate
    raise FileNotFoundError(
        "Stockfish was not found. Pass --engine with the path to its executable."
    )


def format_score(score: chess.engine.PovScore) -> str:
    white = score.white()
    mate = white.mate()
    if mate is not None:
        return f"mate in {mate} (White perspective)"
    cp = white.score()
    return f"{cp / 100:+.2f} pawns (White perspective)" if cp is not None else "unknown"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fen", nargs="?", help="FEN position in quotes")
    parser.add_argument("--pgn", type=Path, help="PGN game to analyze")
    parser.add_argument("--ply", type=int, help="position after this many half-moves in the PGN (default: last)")
    parser.add_argument("--depth", type=int, default=12, help="search depth (default: 12)")
    parser.add_argument("--engine", help="path to the Stockfish executable")
    args = parser.parse_args()

    if args.depth < 1:
        parser.error("--depth must be at least 1")
    if args.pgn and args.fen:
        parser.error("use either a FEN or --pgn")
    if args.ply is not None and not args.pgn:
        parser.error("--ply requires --pgn")
    if args.ply is not None and args.ply < 0:
        parser.error("--ply must be zero or greater")
    if args.pgn:
        try:
            with args.pgn.open(encoding="utf-8-sig") as file:
                game = chess.pgn.read_game(file)
        except OSError as exc:
            parser.error(f"cannot read PGN: {exc}")
        if game is None:
            parser.error("PGN contains no game")
        if game.errors:
            parser.error(f"PGN has an invalid move: {game.errors[0]}")
        moves = list(game.mainline_moves())
        ply = len(moves) if args.ply is None else args.ply
        if ply > len(moves):
            parser.error(f"--ply exceeds the game's {len(moves)} half-moves")
        board = game.board()
        for move in moves[:ply]:
            board.push(move)
        print(f"PGN: {args.pgn} | position after {ply} half-moves")
    else:
        try:
            board = chess.Board(args.fen or chess.STARTING_FEN)
        except ValueError as exc:
            parser.error(f"invalid FEN: {exc}")
    if not board.is_valid():
        parser.error("invalid chess position in FEN")

    try:
        with chess.engine.SimpleEngine.popen_uci(engine_path(args.engine), timeout=20) as engine:
            info = engine.analyse(board, chess.engine.Limit(depth=args.depth))
            print(f"Engine: {engine.id.get('name', 'Stockfish')}")
    except (FileNotFoundError, OSError, chess.engine.EngineError, chess.engine.EngineTerminatedError) as exc:
        print(f"Engine error: {exc}", file=sys.stderr)
        return 1

    print(f"FEN: {board.fen()}")
    print(f"Depth: {info.get('depth', 'unknown')}")
    if "score" in info:
        print(f"Evaluation: {format_score(info['score'])}")
    pv = info.get("pv", [])
    if pv:
        print(f"Best move: {board.san(pv[0])} ({pv[0].uci()})")
        print(f"Main line: {board.variation_san(pv)}")
    else:
        print("No legal move (game over).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
