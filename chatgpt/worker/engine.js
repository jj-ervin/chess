import { Chess } from "chess.js";
import { GameError, play, uci } from "./game.js";

export function validateAnalysis(fen, data, depth) {
  if (!data || data.success !== true)
    throw new GameError(
      "Stockfish is temporarily unavailable. Please try again.",
      503,
    );
  const best = /^bestmove ([a-h][1-8][a-h][1-8][qrbn]?)(?:\s|$)/.exec(
    data.bestmove || "",
  )?.[1];
  const raw = (data.continuation || "").trim().split(/\s+/).filter(Boolean);
  if (!best || !raw.length || raw[0] !== best)
    throw new GameError(
      "The engine returned an incomplete line. Please try again.",
      502,
    );
  const board = new Chess(fen);
  const steps = [];
  for (const text of raw) {
    const side = board.turn() === "w" ? "White" : "Black";
    let move;
    try {
      move = play(board, text);
    } catch {
      throw new GameError(
        "The engine line does not match this board. Please try again.",
        502,
      );
    }
    steps.push({ uci: uci(move), san: move.san, side });
  }
  if (
    data.evaluation !== null &&
    (typeof data.evaluation !== "number" || !Number.isFinite(data.evaluation))
  ) {
    throw new GameError("The engine returned an invalid evaluation.", 502);
  }
  if (data.mate !== null && !Number.isInteger(data.mate))
    throw new GameError("The engine returned an invalid mate score.", 502);
  return {
    fen,
    engine: "Stockfish via StockfishOnline",
    depth,
    evaluation_white: data.evaluation,
    mate_white: data.mate,
    best_move: best,
    steps,
    checked_at: new Date().toISOString(),
    perspective:
      "Positive evaluations favor White. The engine receives FEN; game repetition is checked separately.",
    expected_reply: steps[1] || null,
  };
}

export async function stockfish(fen, depth = 12, fetcher = fetch) {
  const url = new URL("https://stockfish.online/api/s/v2.php");
  url.searchParams.set("fen", fen);
  url.searchParams.set("depth", String(depth));
  try {
    const response = await fetcher(url, {
      headers: { Accept: "application/json" },
      signal: AbortSignal.timeout(25000),
    });
    if (!response.ok)
      throw new GameError(
        "Stockfish is temporarily unavailable. Please try again.",
        503,
      );
    return validateAnalysis(fen, await response.json(), depth);
  } catch (error) {
    if (error instanceof GameError) throw error;
    throw new GameError("Could not reach Stockfish. Please try again.", 503);
  }
}

export async function analyze(db, board, depth, engine = stockfish) {
  if (board.isGameOver())
    return {
      fen: board.fen(),
      engine: "Game rules",
      depth: 0,
      best_move: null,
      steps: [],
      expected_reply: null,
      terminal: true,
      checked_at: new Date().toISOString(),
    };
  const key = `${board.fen()}|${depth}`;
  const cached = await db
    .prepare(
      "SELECT result_json, created_at FROM chess_analysis WHERE cache_key = ?",
    )
    .bind(key)
    .first();
  if (cached && Date.now() - cached.created_at < 86400000)
    return JSON.parse(cached.result_json);
  const result = await engine(board.fen(), depth);
  await db
    .prepare(
      "INSERT INTO chess_analysis(cache_key, result_json, created_at) VALUES(?, ?, ?) ON CONFLICT(cache_key) DO UPDATE SET result_json = excluded.result_json, created_at = excluded.created_at",
    )
    .bind(key, JSON.stringify(result), Date.now())
    .run();
  return result;
}
