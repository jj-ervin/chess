# Chess tools

Active development focuses on our [hosted ChatGPT chess coach](chatgpt/README.md), with a shared board, Stockfish-checked variations, and persistent personal strategy notes. [Open Chess in ChatGPT](https://chatgpt.com/plugins/plugin_asdk_app_sites_7be7843ed95c8191839ff4d677570526/app/open_board). The Android Flutter source is in `mobile/`, and the Python/browser tools below are retained for later desktop work.

Local chess utilities and a playable browser board using Python, python-chess, and Stockfish. Lichess is not required. The board saves moves as PGN automatically and exposes the current game to ChatGPT through MCP.

## Setup

Install `python-chess` with `python -m pip install python-chess`. Set `STOCKFISH_EXECUTABLE` to the full path of your Stockfish executable, or add its folder to `PATH`. You can also pass `--engine` to the analyzer. The analyzer has a fallback path for the original local Windows setup.

For the browser app on Windows, create its environment once:

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
```

Double-click `start_chess.cmd` to open the board, or run `.\.venv\Scripts\python.exe app.py` and visit `http://127.0.0.1:8787/board`. Keep the server window open while playing. You play White: select a piece and then a destination square, and Stockfish (Skill Level 5) automatically replies as Black. Undo takes back both moves in the turn. The current game is saved to `data/current_game.pgn` after each turn. Starting a new game archives the previous game under `data/games/`. Those personal game files are ignored by Git.

The same server exposes `http://127.0.0.1:8787/mcp` with `get_game`, `play_move`, `undo_move`, `new_game`, and `analyze_position` tools plus an interactive board resource. A private Secure MCP Tunnel can connect it to ChatGPT without opening an inbound port. ChatGPT connection requires a configured tunnel and local `tunnel-client` process; the browser board works without them. See [OpenAI's Secure MCP Tunnel guide](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels) for tunnel setup and ChatGPT plugin connection.

Inside ChatGPT, the board has **Ask ChatGPT** for coaching on the current position without typing the moves. Turn on **Coach after each move** to request advice automatically after each Stockfish reply. These controls use ChatGPT's in-chat app bridge and appear only on the board embedded in a ChatGPT conversation.

## Coaching on the board

Select **What’s my plan?** in either the local browser or the embedded ChatGPT board. It compares up to two Stockfish candidate moves, explains the first move, lists attacked pieces, and shows the expected reply and continuation. Choose **Highlight this option** to mark your move in blue and the expected reply with a red dashed outline. These outlines show square locations on the current board. Turn on **Show plans after each turn** to refresh the coaching automatically after Black replies.

The explanations come from board facts and Stockfish lines at depth 12. The expected reply is a prediction, and deeper analysis can change the ranking. Attacked pieces can be defended or deliberately sacrificed. Evaluations use White’s perspective. The coaching is cleared whenever the position changes. Ask ChatGPT can provide conversational explanations using the new `coach_position` tool to verify the current position and candidate moves.

For the connected launcher on this Windows setup, the private tunnel profile and verified ARM64 tunnel client live in `.tools/` and are ignored by Git. Create a **Restricted** runtime API key in [Platform Runtime API keys](https://platform.openai.com/settings/organization/api-keys) with **Tunnels Read + Use**. Copy it, then run `powershell -File .\save_runtime_key.ps1 -FromClipboard` once. This encrypts the key for the current Windows user in `.tools/`; it is never committed. Double-click `start_connected.cmd` to run the board and tunnel together. Close it with Ctrl+C. In ChatGPT Plugins, add a custom MCP server using the existing private **Local Chess** tunnel, then install the resulting private plugin and open its chess board tool in chat.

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

