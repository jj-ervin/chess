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

    def coach(self, depth: int = 12) -> dict:
        """Explain two engine candidates, tied to an immutable game snapshot."""
        if not isinstance(depth, int) or not 1 <= depth <= 20:
            raise ValueError("Depth must be between 1 and 20")
        with self.lock:
            game = self.snapshot()
            board = self.game.end().board()
        coaching = {"fen": board.fen(), "plans": [], "warnings": [],
                    "engine": "Stockfish", "depth": depth}
        if board.is_game_over():
            coaching["summary"] = f"Game over ({board.result()}). Review the moves or start a new game."
            return {"game": game, "coaching": coaching}
        side = "White" if board.turn else "Black"
        coaching["summary"] = f"{side} to move. Compare the engine options before choosing your plan."
        if board.is_check():
            coaching["warnings"].append(f"{side} is in check. Your next move must answer the check.")
        for square, piece in sorted(board.piece_map().items()):
            if piece.color != board.turn or piece.piece_type == chess.KING:
                continue
            for attacker in sorted(board.attackers(not board.turn, square)):
                enemy = board.piece_at(attacker)
                coaching["warnings"].append(
                    f"{'Black' if enemy.color == chess.BLACK else 'White'} "
                    f"{chess.piece_name(enemy.piece_type)} on {chess.square_name(attacker)} "
                    f"attacks your {chess.piece_name(piece.piece_type)} on {chess.square_name(square)}."
                )
        with chess.engine.SimpleEngine.popen_uci(engine_path(None), timeout=20) as engine:
            lines = engine.analyse(board, chess.engine.Limit(depth=depth), multipv=2)
            coaching["engine"] = engine.id.get("name", "Stockfish")
        for info in lines:
            pv = info.get("pv", [])[:4]
            if not pv:
                continue
            move = pv[0]
            piece = board.piece_at(move.from_square)
            source, target = chess.square_name(move.from_square), chess.square_name(move.to_square)
            after = board.copy()
            after.push(move)
            explanation = f"Move your {chess.piece_name(piece.piece_type)} from {source} to {target}."
            if board.is_castling(move):
                explanation = "Castle to move your king toward the corner and bring your rook toward the center."
            elif board.is_capture(move):
                captured = board.piece_at(move.to_square)
                captured_name = chess.piece_name(captured.piece_type) if captured else "pawn"
                explanation += f" This captures the {captured_name} on {target}." if captured else " This captures a pawn en passant."
            elif piece.piece_type in (chess.KNIGHT, chess.BISHOP) and chess.square_rank(move.from_square) in (0, 7):
                explanation += " Develop this piece so it can take part in the game."
            elif piece.piece_type == chess.PAWN and chess.square_file(move.to_square) in (3, 4):
                explanation += " This pawn occupies a central file."
            if move.promotion:
                explanation += f" Promote to a {chess.piece_name(move.promotion)}."
            if after.is_check():
                explanation += " This gives check."
            steps = []
            replay = board.copy()
            for candidate in pv:
                steps.append({"move": candidate.uci(), "san": replay.san(candidate),
                              "side": "White" if replay.turn else "Black"})
                replay.push(candidate)
            coaching["plans"].append({
                "move": move.uci(), "san": board.san(move), "explanation": explanation,
                "reply": steps[1] if len(steps) > 1 else None,
                "ends_game": after.is_game_over(),
                "line": board.variation_san(pv), "steps": steps,
                "evaluation": format_score(info["score"]) if "score" in info else "unknown",
                "depth": info.get("depth", depth),
            })
        return {"game": game, "coaching": coaching}

