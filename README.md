# Chess tools

Local chess utilities using Python, python-chess, and Stockfish. Lichess is not required.

## Setup

Install `python-chess` with `python -m pip install python-chess`. Set `STOCKFISH_EXECUTABLE` to the full path of your Stockfish executable, or add its folder to `PATH`. You can also pass `--engine` to the analyzer. The analyzer has a fallback path for the original local Windows setup.

## Analyze a position

```powershell
python .\analyze_fen.py
python .\analyze_fen.py '7k/8/5K2/8/8/8/6Q1/8 w - - 0 1' --depth 10
```

## Create and analyze a game

Use standard move notation, such as `Nf3` and `O-O`. The result defaults to `*` for an unfinished or unknown game.

```powershell
python .\make_pgn.py my_game.pgn --white "Me" --black "Opponent" --moves "e4 e5 Nf3 Nc6 Bb5 a6"
python .\analyze_fen.py --pgn my_game.pgn
python .\analyze_fen.py --pgn my_game.pgn --ply 4
```

`--ply 4` analyzes the position after four half-moves (two moves by each side). `example_game.pgn` is a sample file you can inspect or analyze.
