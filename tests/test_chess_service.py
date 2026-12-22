import tempfile
import unittest
from pathlib import Path

from chess_service import ChessService


class PredictableChessService(ChessService):
    @staticmethod
    def _computer_move(board):
        return board.parse_san("e5")


class ChessServiceTest(unittest.TestCase):
    def test_stockfish_reply_persists_and_undo_restores_player_turn(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "current_game.pgn"
            game = PredictableChessService(path)
            self.assertEqual(game.play_move("e4")["moves"], ["e4", "e5"])
            self.assertEqual(PredictableChessService(path).snapshot()["moves"], ["e4", "e5"])
            self.assertEqual(game.undo_move()["moves"], [])
            with self.assertRaises(ValueError):
                game.play_move("Ke3")
            self.assertEqual(game.snapshot()["moves"], [])
            game.play_move("e4")
            self.assertEqual(game.new_game()["moves"], [])
            archived = list((path.parent / "games").glob("*.pgn"))
            self.assertEqual(len(archived), 1)
            self.assertIn("1. e4 e5", archived[0].read_text(encoding="utf-8"))

    def test_engine_failure_does_not_record_half_a_turn(self):
        class FailedEngine(ChessService):
            @staticmethod
            def _computer_move(board):
                raise OSError("Engine unavailable")

        with tempfile.TemporaryDirectory() as directory:
            game = FailedEngine(Path(directory) / "current_game.pgn")
            with self.assertRaises(OSError):
                game.play_move("e4")
            self.assertEqual(game.snapshot()["moves"], [])


if __name__ == "__main__":
    unittest.main()
