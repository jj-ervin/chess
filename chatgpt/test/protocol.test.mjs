import test from "node:test";
import assert from "node:assert/strict";
import { handleRequest } from "../dist/server/index.js";
import { database, fakeEngine } from "./support.mjs";

function request(method, params = {}) {
  return new Request("https://chess.test/mcp", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }),
  });
}

test("MCP discovery, tools, resource, and game calls expose the shared board", async () => {
  const db = database(),
    env = { DB: db };
  const discover = await (
    await handleRequest(request("server/discover"), env)
  ).json();
  assert.deepEqual(discover.result.supportedVersions, ["2026-07-28"]);
  const listed = await (await handleRequest(request("tools/list"), env)).json();
  const open = listed.result.tools.find((tool) => tool.name === "open_board");
  assert.ok(
    open._meta["openai/ui"].entrypoints.some(
      (entry) => entry.type === "thread",
    ),
  );
  const resource = await (
    await handleRequest(
      request("resources/read", { uri: "ui://chess/board-v2.html" }),
      env,
    )
  ).json();
  assert.match(resource.result.contents[0].text, /Ask coach/);
  assert.equal(
    resource.result.contents[0]._meta["openai/ui"].preferredDisplayMode,
    "inline",
  );
  const previousResource = await (
    await handleRequest(
      request("resources/read", { uri: "ui://chess/board.html" }),
      env,
    )
  ).json();
  assert.match(previousResource.result.contents[0].text, /Ask coach/);
  const game = await (
    await handleRequest(
      request("tools/call", { name: "get_game", arguments: {} }),
      env,
    )
  ).json();
  assert.equal(game.result.structuredContent.game.legal_moves.length, 20);
  db.close();
});

test("MCP errors are explicit and leave the game consistent", async () => {
  const db = database(),
    env = { DB: db };
  const result = await (
    await handleRequest(
      request("tools/call", {
        name: "play_move",
        arguments: { revision: 0, move: "Ke3" },
      }),
      env,
      fakeEngine,
    )
  ).json();
  assert.equal(result.result.isError, true);
  const state = await (
    await handleRequest(
      request("tools/call", { name: "get_game", arguments: {} }),
      env,
    )
  ).json();
  assert.deepEqual(state.result.structuredContent.game.moves, []);
  db.close();
});

test("HTTP rejects foreign origins and malformed JSON-RPC requests", async () => {
  const db = database(),
    env = { DB: db };
  const foreign = new Request("https://chess.test/api/action", {
    method: "POST",
    headers: { Origin: "https://other.test" },
    body: "{}",
  });
  assert.equal((await handleRequest(foreign, env)).status, 403);
  const malformed = new Request("https://chess.test/mcp", {
    method: "POST",
    body: "null",
  });
  assert.equal((await handleRequest(malformed, env)).status, 400);
  db.close();
});
