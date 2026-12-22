import tempfile
import unittest
from pathlib import Path

from chess_service import ChessService


class ChessServiceTest(unittest.TestCase):
    def test_moves_persist_and_new_game_archives(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "current_game.pgn"
            game = ChessService(path)
            self.assertEqual(game.play_move("e4")["moves"], ["e4"])
            self.assertEqual(game.play_move("e7e5")["moves"], ["e4", "e5"])
            self.assertEqual(ChessService(path).snapshot()["moves"], ["e4", "e5"])
            self.assertEqual(game.undo_move()["moves"], ["e4"])
            with self.assertRaises(ValueError):
                game.play_move("Ke3")
            self.assertEqual(game.new_game()["moves"], [])
            archived = list((path.parent / "games").glob("*.pgn"))
            self.assertEqual(len(archived), 1)
            self.assertIn("1. e4", archived[0].read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
