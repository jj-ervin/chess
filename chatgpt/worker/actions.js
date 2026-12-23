import {
  GameError,
  play,
  uci,
  restore,
  snapshot,
  loadState,
  saveState,
  checkRevision,
  archive,
  boardData,
} from "./game.js";
import { analyze, stockfish } from "./engine.js";

export async function runAction(db, name, args = {}, engine = stockfish) {
  const loaded = await loadState(db);
  const { state, revision } = loaded;
  const board = restore(state.moves);
  if (name === "open_board" || name === "get_game")
    return { game: snapshot(state, revision) };
  if (name === "analyze_position" || name === "test_line") {
    if (args.revision !== undefined) checkRevision(args, revision);
    const tested = [];
    if (name === "test_line") {
      if (
        !Array.isArray(args.moves) ||
        !args.moves.length ||
        args.moves.length > 16
      )
        throw new GameError("Supply between 1 and 16 moves to test.");
      for (const move of args.moves) {
        if (typeof move !== "string")
          throw new GameError("Moves must be SAN or UCI strings.");
        if (board.isGameOver())
          throw new GameError("The test line continues after the game ends.");
        tested.push(play(board, move).san);
      }
    }
    const analysis = await analyze(db, board, 12, engine);
    if ((await loadState(db)).revision !== revision)
      throw new GameError(
        "The game changed while Stockfish was thinking. Refresh before using this analysis.",
        409,
      );
    return {
      game: snapshot(state, revision),
      analysis,
      ...(tested.length
        ? {
            preview: {
              ...boardData(board),
              tested_line: tested,
              label: "Practice variation. The saved game is unchanged.",
            },
          }
        : {}),
    };
  }
  checkRevision(args, revision);
  if (name === "play_move") {
    if (board.turn() !== "w" || board.isGameOver())
      throw new GameError("White cannot move in this position.");
    if (typeof args.move !== "string") throw new GameError("Supply a move.");
    const human = play(board, args.move);
    state.moves.push(uci(human));
    if (!board.isGameOver()) {
      const reply = await analyze(db, board, state.reply_depth, engine);
      const computer = play(board, reply.best_move);
      state.moves.push(uci(computer));
    }
  } else if (name === "undo_turn") {
    if (!state.moves.length) throw new GameError("There is no turn to undo.");
    board.undo();
    state.moves.pop();
    if (board.turn() === "b" && state.moves.length) {
      board.undo();
      state.moves.pop();
    }
  } else if (name === "new_game") {
    if (
      args.reply_depth !== undefined &&
      ![4, 6, 10, 12].includes(args.reply_depth)
    )
      throw new GameError("Choose a search depth of 4, 6, 10, or 12.");
    archive(state);
    state.moves = [];
    state.reply_depth = args.reply_depth ?? state.reply_depth;
    state.strategy.working_plan = "";
  } else if (name === "restore_game") {
    const saved = state.archives.find((game) => game.id === args.game_id);
    if (!saved) throw new GameError("That saved game could not be found.");
    const moves = saved.moves.slice();
    archive(state);
    state.moves = moves;
    state.strategy.working_plan = "";
  } else if (name === "save_strategy") {
    for (const field of ["style", "working_plan"]) {
      if (args[field] !== undefined) {
        if (typeof args[field] !== "string" || args[field].length > 8000)
          throw new GameError(
            "Strategy notes must be text under 8,000 characters.",
          );
        state.strategy[field] = args[field];
      }
    }
    if (args.goals !== undefined) {
      if (
        !Array.isArray(args.goals) ||
        args.goals.length > 12 ||
        args.goals.some(
          (goal) => typeof goal !== "string" || goal.length > 1000,
        )
      )
        throw new GameError("Supply up to 12 short practice goals.");
      state.strategy.goals = args.goals;
    }
    if (args.observation !== undefined) {
      if (
        typeof args.observation !== "string" ||
        args.observation.length > 4000
      )
        throw new GameError(
          "Keep each learning observation under 4,000 characters.",
        );
      if (args.observation.trim())
        state.strategy.observations.push({
          text: args.observation,
          fen: board.fen(),
          date: new Date().toISOString(),
        });
    }
  } else throw new GameError("Unknown action.", 404);
  const nextRevision = await saveState(db, state, revision);
  return { game: snapshot(state, nextRevision) };
}
