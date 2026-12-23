import { DatabaseSync } from "node:sqlite";
import { readFileSync } from "node:fs";
import { Chess } from "chess.js";
import { validateAnalysis } from "../worker/engine.js";
import { uci } from "../worker/game.js";

export function database() {
  const sqlite = new DatabaseSync(":memory:");
  sqlite.exec(
    readFileSync(new URL("../drizzle/0000_chess.sql", import.meta.url), "utf8"),
  );
  function statement(sql, args = []) {
    return {
      bind: (...values) => statement(sql, values),
      first: async () => sqlite.prepare(sql).get(...args) || null,
      run: async () => ({
        meta: { changes: sqlite.prepare(sql).run(...args).changes },
      }),
    };
  }
  return { prepare: (sql) => statement(sql), close: () => sqlite.close() };
}

export async function fakeEngine(fen, depth) {
  const board = new Chess(fen),
    moves = board.moves({ verbose: true });
  const first =
    moves.find((move) => move.san === (board.turn() === "b" ? "e5" : "e4")) ||
    moves[0];
  const pv = [uci(first)];
  board.move(first.san);
  if (!board.isGameOver()) pv.push(uci(board.moves({ verbose: true })[0]));
  return validateAnalysis(
    fen,
    {
      success: true,
      bestmove: `bestmove ${pv[0]}`,
      continuation: pv.join(" "),
      evaluation: 0.2,
      mate: null,
    },
    depth,
  );
}
