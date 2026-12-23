import test from "node:test";
import assert from "node:assert/strict";
import { Chess } from "chess.js";
import { database, fakeEngine } from "./support.mjs";
import { runAction } from "../worker/actions.js";
import { initialState, loadState, saveState } from "../worker/game.js";
import { validateAnalysis } from "../worker/engine.js";

test("fresh board exposes legal moves and personal style without a write", async () => {
  const db = database();
  const result = await runAction(db, "get_game");
  assert.equal(result.game.legal_moves.length, 20);
  assert.equal(result.game.revision, 0);
  assert.match(result.game.strategy.style, /knight/i);
  db.close();
});

test("play, persisted reload, and turn undo use one authoritative game", async () => {
  const db = database();
  const played = await runAction(
    db,
    "play_move",
    { revision: 0, move: "e4" },
    fakeEngine,
  );
  assert.deepEqual(played.game.moves, ["e4", "e5"]);
  assert.deepEqual((await runAction(db, "get_game")).game.moves, ["e4", "e5"]);
  const undone = await runAction(db, "undo_turn", { revision: 1 });
  assert.deepEqual(undone.game.moves, []);
  assert.equal(undone.game.fen, new Chess().fen());
  db.close();
});

test("engine failure preserves the complete previous turn", async () => {
  const db = database();
  await assert.rejects(
    runAction(db, "play_move", { revision: 0, move: "g4" }, async () => {
      throw new Error("offline");
    }),
    /offline/,
  );
  assert.equal((await loadState(db)).revision, 0);
  assert.deepEqual((await loadState(db)).state.moves, []);
  db.close();
});

test("a hypothetical line is checked without changing the played game", async () => {
  const db = database();
  const result = await runAction(
    db,
    "test_line",
    { revision: 0, moves: ["g4", "d5", "Bg2", "Bxg4"] },
    fakeEngine,
  );
  assert.deepEqual(result.preview.tested_line, ["g4", "d5", "Bg2", "Bxg4"]);
  assert.deepEqual(result.game.moves, []);
  assert.equal(result.analysis.fen, result.preview.fen);
  assert.deepEqual((await loadState(db)).state.moves, []);
  db.close();
});

test("illegal variations and stale revisions are rejected", async () => {
  const db = database();
  await assert.rejects(
    runAction(db, "test_line", { revision: 0, moves: ["e2e5"] }, fakeEngine),
    /Illegal move/,
  );
  await runAction(db, "save_strategy", {
    revision: 0,
    working_plan: "Develop a knight",
  });
  await assert.rejects(
    runAction(db, "play_move", { revision: 0, move: "e4" }, fakeEngine),
    /game changed/i,
  );
  db.close();
});

test("concurrent moves cannot overwrite one another", async () => {
  const db = database();
  const outcomes = await Promise.allSettled([
    runAction(db, "play_move", { revision: 0, move: "e4" }, fakeEngine),
    runAction(db, "play_move", { revision: 0, move: "d4" }, fakeEngine),
  ]);
  assert.equal(
    outcomes.filter((result) => result.status === "fulfilled").length,
    1,
  );
  assert.equal((await loadState(db)).revision, 1);
  assert.equal((await loadState(db)).state.moves.length, 2);
  db.close();
});

test("analysis is cached only for its exact position and search depth", async () => {
  const db = database();
  let calls = 0;
  const engine = async (...args) => {
    calls++;
    return fakeEngine(...args);
  };
  await runAction(db, "analyze_position", {}, engine);
  await runAction(db, "analyze_position", {}, engine);
  assert.equal(calls, 1);
  await runAction(db, "test_line", { revision: 0, moves: ["g4"] }, engine);
  assert.equal(calls, 2);
  db.close();
});

test("analysis detects a game revision change during the engine request", async () => {
  const db = database();
  const engine = async (...args) => {
    await runAction(db, "save_strategy", {
      revision: 0,
      working_plan: "Watch the center",
    });
    return fakeEngine(...args);
  };
  await assert.rejects(
    runAction(db, "analyze_position", {}, engine),
    /game changed/i,
  );
  db.close();
});

test("strategy and learning survive new games and archived game restoration", async () => {
  const db = database();
  await runAction(db, "save_strategy", {
    revision: 0,
    style: "Knights and active rooks",
    goals: ["Develop before attacking"],
    observation: "Check pawn attacks before moving the queen",
  });
  await runAction(db, "play_move", { revision: 1, move: "e4" }, fakeEngine);
  const fresh = await runAction(db, "new_game", { revision: 2 });
  assert.equal(fresh.game.strategy.observations.length, 1);
  assert.equal(fresh.game.strategy.style, "Knights and active rooks");
  assert.equal(fresh.game.archives.length, 1);
  const restored = await runAction(db, "restore_game", {
    revision: 3,
    game_id: fresh.game.archives[0].id,
  });
  assert.deepEqual(restored.game.moves, ["e4", "e5"]);
  assert.deepEqual(restored.game.strategy.goals, ["Develop before attacking"]);
  db.close();
});

test("undo after a final White move takes back one half-move", async () => {
  const db = database(),
    state = initialState();
  state.moves = ["e2e4", "e7e5", "d1h5", "b8c6", "f1c4", "g8f6", "h5f7"];
  await saveState(db, state, 0);
  const result = await runAction(db, "undo_turn", { revision: 1 });
  assert.equal(result.game.moves.length, 6);
  assert.equal(result.game.result, "*");
  assert.equal(result.game.turn, "White");
  db.close();
});

test("threat information identifies the bishop after g4 d5", async () => {
  const db = database(),
    state = initialState();
  state.moves = ["g2g4", "d7d5"];
  await saveState(db, state, 0);
  const result = await runAction(db, "get_game");
  assert.ok(
    result.game.threats.some(
      (threat) =>
        threat.piece === "White pawn on g4" &&
        threat.attacked_by.includes("Black bishop on c8"),
    ),
  );
  db.close();
});

test("engine output is fully validated before it can become advice", () => {
  const fen = new Chess().fen();
  const data = {
    success: true,
    bestmove: "bestmove e2e4",
    continuation: "e2e4 e7e5",
    evaluation: 0.3,
    mate: null,
  };
  assert.deepEqual(
    validateAnalysis(fen, data, 12).steps.map((step) => step.san),
    ["e4", "e5"],
  );
  assert.throws(
    () => validateAnalysis(fen, { ...data, continuation: "e2e4 e7e4" }, 12),
    /does not match/,
  );
  assert.throws(
    () => validateAnalysis(fen, { ...data, continuation: "d2d4" }, 12),
    /incomplete/,
  );
  assert.throws(
    () => validateAnalysis(fen, { ...data, evaluation: NaN }, 12),
    /invalid evaluation/,
  );
});
