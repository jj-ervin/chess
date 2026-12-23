import { Chess } from "chess.js";

export class GameError extends Error {
  constructor(message, status = 400) {
    super(message);
    this.status = status;
  }
}

export function initialState() {
  return {
    moves: [],
    reply_depth: 6,
    archives: [],
    strategy: {
      style:
        "I enjoy knight incursions behind pawn lines, active rooks on the b- and g-files, and pawn promotions.",
      working_plan: "",
      goals: [],
      observations: [],
    },
  };
}

export function play(board, text) {
  try {
    let move;
    if (/^[a-h][1-8][a-h][1-8][qrbn]?$/.test(text)) {
      move = board.move({
        from: text.slice(0, 2),
        to: text.slice(2, 4),
        ...(text[4] ? { promotion: text[4] } : {}),
      });
    } else move = board.move(text, { strict: true });
    return move;
  } catch {
    throw new GameError(`Illegal move in this position: ${text}`);
  }
}

export function uci(move) {
  return move.from + move.to + (move.promotion || "");
}

export function restore(moves) {
  const board = new Chess();
  for (const move of moves) play(board, move);
  return board;
}

export function boardData(board) {
  const pieces = Object.fromEntries(
    board
      .board()
      .flat()
      .filter(Boolean)
      .map((p) => [p.square, p.color === "w" ? p.type.toUpperCase() : p.type]),
  );
  const legal = board
    .moves({ verbose: true })
    .map((move) => ({
      uci: uci(move),
      san: move.san,
      from: move.from,
      to: move.to,
      promotion: move.promotion || null,
    }));
  let result = "*";
  if (board.isCheckmate()) result = board.turn() === "w" ? "0-1" : "1-0";
  else if (board.isDraw()) result = "1/2-1/2";
  return {
    fen: board.fen(),
    pieces,
    turn: board.turn() === "w" ? "White" : "Black",
    check: board.isCheck(),
    result,
    legal_moves: legal,
    moves: board.history(),
    uci_moves: board.history({ verbose: true }).map(uci),
    pgn: board.pgn(),
    last_move: board.history({ verbose: true }).slice(-1).map(uci)[0] || null,
  };
}

export function threats(board) {
  const names = {
    p: "pawn",
    n: "knight",
    b: "bishop",
    r: "rook",
    q: "queen",
    k: "king",
  };
  const result = [];
  if (board.isCheck())
    result.push(`${board.turn() === "w" ? "White" : "Black"} is in check.`);
  for (const type of ["q", "r", "b", "n", "p"]) {
    for (const piece of board.board().flat().filter(Boolean)) {
      if (piece.color !== "w" || piece.type !== type) continue;
      const from = board.attackers(piece.square, "b");
      if (from.length)
        result.push({
          piece: `White ${names[type]} on ${piece.square}`,
          attacked_by: from.map(
            (square) => `Black ${names[board.get(square).type]} on ${square}`,
          ),
          note: "An attack can involve a defended or pinned piece. Check the continuation.",
        });
    }
  }
  return result;
}

export function snapshot(state, revision) {
  const board = restore(state.moves);
  return {
    ...boardData(board),
    revision,
    strategy: state.strategy,
    threats: threats(board),
    reply_depth: state.reply_depth,
    archives: state.archives.map((game) => ({
      id: game.id,
      date: game.date,
      move_count: game.moves.length,
      result: game.result,
    })),
  };
}

export async function loadState(db) {
  const row = await db
    .prepare("SELECT state_json, revision FROM chess_sessions WHERE id = ?")
    .bind("main")
    .first();
  return row
    ? { state: JSON.parse(row.state_json), revision: row.revision }
    : { state: initialState(), revision: 0 };
}

export async function saveState(db, state, revision) {
  const result = await db
    .prepare(
      `INSERT INTO chess_sessions(id, state_json, revision, updated_at)
    VALUES(?, ?, 1, ?)
    ON CONFLICT(id) DO UPDATE SET state_json = excluded.state_json,
      revision = chess_sessions.revision + 1, updated_at = excluded.updated_at
    WHERE chess_sessions.revision = ?`,
    )
    .bind("main", JSON.stringify(state), new Date().toISOString(), revision)
    .run();
  if (result.meta.changes !== 1)
    throw new GameError(
      "The game changed. Refresh the board before trying that action.",
      409,
    );
  return revision + 1;
}

export function checkRevision(args, revision) {
  if (!Number.isInteger(args.revision) || args.revision !== revision) {
    throw new GameError(
      "The game changed. Read the current game and use its revision.",
      409,
    );
  }
}

export function archive(state) {
  if (!state.moves.length) return;
  const board = restore(state.moves);
  state.archives.push({
    id: crypto.randomUUID(),
    date: new Date().toISOString(),
    moves: state.moves.slice(),
    result: boardData(board).result,
  });
  if (state.archives.length > 50) state.archives = state.archives.slice(-50);
}
