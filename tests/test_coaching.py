import tempfile
import unittest
from pathlib import Path
from unittest.mock import MagicMock, patch

import chess
import chess.engine
import chess.pgn

from chess_service import ChessService


class CoachingTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.service = ChessService(Path(self.directory.name) / "current_game.pgn")

    def load_moves(self, moves):
        board = chess.Board()
        for san in moves:
            board.push_san(san)
        self.service.game = chess.pgn.Game.from_board(board)
        return board

    def test_candidates_and_attacked_pawn_match_the_exact_position(self):
        board = self.load_moves(["g4", "d5"])
        lines = []
        for moves in (["Bg2", "Bxg4", "c4"], ["h3", "e5", "Bg2"]):
            replay = board.copy()
            pv = []
            for san in moves:
                pv.append(replay.parse_san(san))
                replay.push(pv[-1])
            lines.append({"pv": pv, "score": chess.engine.PovScore(chess.engine.Cp(-80), chess.WHITE), "depth": 12})
        engine = MagicMock()
        engine.id = {"name": "test engine"}
        engine.analyse.return_value = lines
        original = self.service.snapshot()
        with patch("chess_service.engine_path", return_value="engine"), patch(
            "chess_service.chess.engine.SimpleEngine.popen_uci"
        ) as start:
            start.return_value.__enter__.return_value = engine
            result = self.service.coach()
        self.assertEqual(self.service.snapshot(), original)
        self.assertFalse(self.service.path.exists())
        self.assertEqual(result["game"]["fen"], result["coaching"]["fen"])
        self.assertIn("Black bishop on c8 attacks your pawn on g4.", result["coaching"]["warnings"])
        self.assertEqual(len(result["coaching"]["plans"]), 2)
        for plan in result["coaching"]["plans"]:
            replay = board.copy()
            for step in plan["steps"]:
                move = replay.parse_uci(step["move"])
                self.assertEqual(step["san"], replay.san(move))
                replay.push(move)
            self.assertEqual(plan["reply"]["side"], "Black")
            self.assertIn("White perspective", plan["evaluation"])

    def test_game_over_does_not_start_engine(self):
        self.load_moves(["f3", "e5", "g4", "Qh4#"])
        with patch("chess_service.chess.engine.SimpleEngine.popen_uci") as start:
            result = self.service.coach()
        start.assert_not_called()
        self.assertEqual(result["coaching"]["plans"], [])
        self.assertIn("Game over", result["coaching"]["summary"])

    def test_check_and_one_legal_option(self):
        board = chess.Board("7k/8/5K1Q/8/8/8/8/8 b - - 0 1")
        self.service.game = chess.pgn.Game.from_board(board)
        self.assertEqual(board.legal_moves.count(), 1)
        engine = MagicMock()
        engine.id = {}
        engine.analyse.return_value = [{"pv": [board.parse_san("Kg8")]}]
        with patch("chess_service.engine_path", return_value="engine"), patch(
            "chess_service.chess.engine.SimpleEngine.popen_uci"
        ) as start:
            start.return_value.__enter__.return_value = engine
            result = self.service.coach()
        self.assertEqual(len(result["coaching"]["plans"]), 1)
        self.assertIn("Black is in check.", result["coaching"]["warnings"][0])

    def test_invalid_depth_and_engine_failure_preserve_game(self):
        for depth in (0, 21, "12"):
            with self.assertRaises(ValueError):
                self.service.coach(depth)
        original = self.service.snapshot()
        with patch("chess_service.engine_path", side_effect=OSError("Engine unavailable")):
            with self.assertRaises(OSError):
                self.service.coach()
        self.assertEqual(self.service.snapshot(), original)


if __name__ == "__main__":
    unittest.main()
