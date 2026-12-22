"""Shared game state for the browser board and ChatGPT tools."""

from datetime import datetime, timezone
from pathlib import Path
from threading import RLock

import chess
import chess.engine
import chess.pgn

from analyze_fen import engine_path, format_score


DATA_DIR = Path(__file__).parent / "data"
CURRENT_GAME = DATA_DIR / "current_game.pgn"


class ChessService:
    def __init__(self, path: Path = CURRENT_GAME):
        self.path = path
        self.lock = RLock()
        self.game = self._load()

    def _load(self) -> chess.pgn.Game:
        if self.path.is_file():
            with self.path.open(encoding="utf-8-sig") as file:
                game = chess.pgn.read_game(file)
            if game is None or game.errors:
                raise ValueError(f"Cannot load saved game: {self.path}")
            game.headers["White"] = "You"
            game.headers["Black"] = "Stockfish"
            return game
        return self._fresh_game()

    @staticmethod
    def _fresh_game() -> chess.pgn.Game:
        game = chess.pgn.Game()
        game.headers["Event"] = "ChatGPT chess board"
        game.headers["White"] = "You"
        game.headers["Black"] = "Stockfish"
        game.headers["Result"] = "*"
        return game

    def _save(self) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        temporary = self.path.with_suffix(".tmp")
        temporary.write_text(str(self.game).rstrip() + "\n", encoding="utf-8")
        temporary.replace(self.path)

    def snapshot(self) -> dict:
        with self.lock:
            board = self.game.end().board()
            moves = []
            replay = self.game.board()
            for move in self.game.mainline_moves():
                moves.append(replay.san(move))
                replay.push(move)
            return {
                "fen": board.fen(),
                "turn": "White" if board.turn else "Black",
                "human_color": "White",
                "opponent": "Stockfish",
                "pieces": {chess.square_name(sq): piece.symbol() for sq, piece in board.piece_map().items()},
                "legal_moves": [move.uci() for move in board.legal_moves],
                "moves": moves,
                "result": board.result() if board.is_game_over() else "*",
                "pgn": str(self.game).rstrip(),
            }

    def play_move(self, move_text: str) -> dict:
        with self.lock:
            board = self.game.end().board()
            if board.turn != chess.WHITE:
                raise ValueError("Stockfish plays Black. Start a new game to play as White.")
            try:
                move = board.parse_uci(move_text)
            except ValueError:
                try:
                    move = board.parse_san(move_text)
                except ValueError as exc:
                    raise ValueError(f"Illegal move: {move_text}") from exc
            board.push(move)
            reply = self._computer_move(board) if not board.is_game_over() else None
            self.game.end().add_variation(move)
            if reply is not None:
                self.game.end().add_variation(reply)
                board.push(reply)
            self.game.headers["Result"] = board.result() if board.is_game_over() else "*"
            self._save()
            return self.snapshot()

    @staticmethod
    def _computer_move(board: chess.Board) -> chess.Move:
        with chess.engine.SimpleEngine.popen_uci(engine_path(None), timeout=20) as engine:
            engine.configure({"Skill Level": 5})
            reply = engine.play(board, chess.engine.Limit(time=0.25)).move
        if reply not in board.legal_moves:
            raise ValueError("Stockfish did not return a legal move")
        return reply

    def undo_move(self) -> dict:
        with self.lock:
            last = self.game.end()
            if last.parent is None:
                raise ValueError("No move to undo")
            last.parent.remove_variation(last)
            if last.parent.parent is not None:
                human_move = self.game.end()
                human_move.parent.remove_variation(human_move)
            self.game.headers["Result"] = "*"
            self._save()
            return self.snapshot()

    def new_game(self) -> dict:
        with self.lock:
            if list(self.game.mainline_moves()):
                archive = self.path.parent / "games"
                archive.mkdir(parents=True, exist_ok=True)
                stamp = datetime.now(timezone.utc).strftime("%Y%m%d-%H%M%S-%f")
                (archive / f"game-{stamp}.pgn").write_text(
                    str(self.game).rstrip() + "\n", encoding="utf-8"
                )
            self.game = self._fresh_game()
            self._save()
            return self.snapshot()

    def analyze(self, depth: int = 10) -> dict:
        if not 1 <= depth <= 20:
            raise ValueError("Depth must be between 1 and 20")
        with self.lock:
            board = self.game.end().board()
        with chess.engine.SimpleEngine.popen_uci(engine_path(None), timeout=20) as engine:
            info = engine.analyse(board, chess.engine.Limit(depth=depth))
            return {
                "fen": board.fen(),
                "engine": engine.id.get("name", "Stockfish"),
                "depth": info.get("depth", depth),
                "evaluation": format_score(info["score"]) if "score" in info else "unknown",
                "best_move": board.san(info["pv"][0]) if info.get("pv") else None,
                "main_line": board.variation_san(info["pv"]) if info.get("pv") else None,
            }
