"""Create a PGN game from moves typed in standard chess notation."""

import argparse
from pathlib import Path
import re

import chess
import chess.pgn


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="new .pgn file to create")
    parser.add_argument("--moves", required=True, help='moves in quotes, e.g. "e4 e5 Nf3 Nc6"')
    parser.add_argument("--white", default="White")
    parser.add_argument("--black", default="Black")
    parser.add_argument("--result", choices=("1-0", "0-1", "1/2-1/2", "*"), default="*")
    args = parser.parse_args()

    if args.output.suffix.lower() != ".pgn":
        parser.error("output filename must end in .pgn")

    game = chess.pgn.Game()
    game.headers["Event"] = "Local game"
    game.headers["White"] = args.white
    game.headers["Black"] = args.black
    game.headers["Result"] = args.result
    board = game.board()
    node = game
    tokens = re.sub(r"\b\d+\.(?:\.\.)?", " ", args.moves).split()
    tokens = [token for token in tokens if token not in ("1-0", "0-1", "1/2-1/2", "*")]
    if not tokens:
        parser.error("provide at least one move")
    for number, token in enumerate(tokens, start=1):
        try:
            move = board.parse_san(token)
        except ValueError as exc:
            parser.error(f"move {number} ({token}) is invalid: {exc}")
        node = node.add_variation(move)
        board.push(move)

    if board.is_game_over() and args.result == "*":
        game.headers["Result"] = board.result()

    try:
        with args.output.open("x", encoding="utf-8", newline="\n") as file:
            print(game, file=file, end="\n\n")
    except FileExistsError:
        parser.error(f"file already exists: {args.output}")
    print(f"Created {args.output} with {len(tokens)} moves ({len(tokens) // 2} full moves).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
