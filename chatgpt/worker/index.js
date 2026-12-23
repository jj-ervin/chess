import boardHTML from "./board.html";
import { tools, instructions } from "./tools.js";
import { runAction } from "./actions.js";
import { GameError } from "./game.js";

const resourceURI = "ui://chess/board-v2.html";
const mimeType = "text/html;profile=mcp-app";
const origin = "https://chess-strategy-board.candidcookie1.chatgpt.site";
const json = (data, status = 200) =>
  Response.json(data, { status, headers: { "Cache-Control": "no-store" } });

export async function handleRequest(request, env, engine) {
  const url = new URL(request.url);
  if (request.method === "GET" && url.pathname === "/health") {
    try {
      await env.DB.prepare("SELECT 1 AS ok").first();
      return json({
        ok: true,
        app: "Chess",
        mcp: true,
        engine_provider: "StockfishOnline",
      });
    } catch {
      return json({ ok: false, error: "Game storage is unavailable." }, 503);
    }
  }
  if (
    request.method === "GET" &&
    (url.pathname === "/" || url.pathname === "/board")
  ) {
    return new Response(boardHTML, {
      headers: {
        "Content-Type": "text/html; charset=utf-8",
        "Cache-Control": "no-store",
      },
    });
  }
  if (url.pathname === "/api/game" && request.method === "GET") {
    try {
      return json(await runAction(env.DB, "get_game", {}, engine));
    } catch (error) {
      return json(
        {
          error:
            error instanceof GameError
              ? error.message
              : "Could not load the game.",
        },
        503,
      );
    }
  }
  if (url.pathname === "/api/action" && request.method === "POST") {
    if (
      request.headers.has("Origin") &&
      request.headers.get("Origin") !== url.origin
    ) {
      return json(
        { error: "This request did not come from the chess board." },
        403,
      );
    }
    try {
      const body = await request.json();
      if (!tools.some((tool) => tool.name === body.name))
        throw new GameError("Unknown tool.", 404);
      return json(
        await runAction(env.DB, body.name, body.arguments || {}, engine),
      );
    } catch (error) {
      return json(
        {
          error:
            error instanceof GameError
              ? error.message
              : "Could not complete this action.",
        },
        error instanceof GameError ? error.status : 500,
      );
    }
  }
  if (url.pathname !== "/mcp" || request.method !== "POST")
    return json({ error: "Not found." }, 404);
  let message;
  try {
    message = await request.json();
  } catch {
    return json(
      {
        jsonrpc: "2.0",
        id: null,
        error: { code: -32700, message: "Invalid JSON" },
      },
      400,
    );
  }
  if (
    !message ||
    Array.isArray(message) ||
    message.jsonrpc !== "2.0" ||
    typeof message.method !== "string"
  ) {
    return json(
      {
        jsonrpc: "2.0",
        id: null,
        error: { code: -32600, message: "Invalid request" },
      },
      400,
    );
  }
  const id = message.id ?? null;
  const respond = (result) => json({ jsonrpc: "2.0", id, result });
  if (message.method?.startsWith("notifications/"))
    return new Response(null, { status: 204 });
  if (message.method === "server/discover") {
    return respond({
      supportedVersions: ["2026-07-28"],
      capabilities: { tools: {}, resources: {} },
      serverInfo: { name: "chess", version: "0.2.0" },
      instructions,
    });
  }
  if (message.method === "initialize") {
    return respond({
      protocolVersion: message.params?.protocolVersion || "2025-11-25",
      capabilities: { tools: {}, resources: {} },
      serverInfo: { name: "chess", version: "0.2.0" },
      instructions,
    });
  }
  if (message.method === "ping") return respond({});
  if (message.method === "tools/list") return respond({ tools });
  if (message.method === "resources/list")
    return respond({
      resources: [
        {
          uri: resourceURI,
          name: "chess-board",
          title: "Chess board",
          mimeType,
        },
      ],
    });
  if (
    message.method === "resources/read" &&
    [resourceURI, "ui://chess/board.html"].includes(message.params?.uri)
  ) {
    return respond({
      contents: [
        {
          uri: message.params.uri,
          mimeType,
          text: boardHTML,
          _meta: {
            ui: { csp: { connectDomains: [origin], resourceDomains: [] } },
            "openai/ui": {
              availableDisplayModes: ["inline", "fullscreen"],
              preferredDisplayMode: "inline",
            },
            "openai/widgetDescription":
              "The shared chess practice board, checked engine analysis, and saved personal strategy.",
          },
        },
      ],
    });
  }
  if (message.method === "tools/call") {
    try {
      const name = message.params?.name;
      if (!tools.some((tool) => tool.name === name))
        throw new GameError("Unknown chess tool.");
      const result = await runAction(
        env.DB,
        name,
        message.params?.arguments || {},
        engine,
      );
      return respond({
        content: [
          {
            type: "text",
            text: `Chess game revision ${result.game.revision}. ${result.preview ? "Practice variation analyzed." : "Current game loaded."}`,
          },
        ],
        structuredContent: result,
        isError: false,
      });
    } catch (error) {
      return respond({
        content: [
          {
            type: "text",
            text:
              error instanceof GameError
                ? error.message
                : "The chess service could not complete that action. Please refresh and retry.",
          },
        ],
        isError: true,
      });
    }
  }
  return json({
    jsonrpc: "2.0",
    id,
    error: { code: -32601, message: "Method not found" },
  });
}

export default { fetch: (request, env) => handleRequest(request, env) };
