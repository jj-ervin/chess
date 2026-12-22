"""Local chessboard and MCP connection for ChatGPT."""

import asyncio
from contextlib import asynccontextmanager
import os
from pathlib import Path
from threading import Timer
import webbrowser

import chess.engine
import uvicorn
from mcp import types
from mcp.server.lowlevel import Server
from mcp.server.lowlevel.helper_types import ReadResourceContents
from mcp.server.streamable_http_manager import StreamableHTTPSessionManager
from mcp.server.transport_security import TransportSecuritySettings
from starlette.applications import Starlette
from starlette.middleware.cors import CORSMiddleware
from starlette.requests import Request
from starlette.responses import HTMLResponse, JSONResponse
from starlette.routing import Route

from chess_service import ChessService


RESOURCE_URI = "ui://chess/board.html"
MIME_TYPE = "text/html;profile=mcp-app"
BOARD_HTML = (Path(__file__).parent / "public" / "board.html").read_text(encoding="utf-8")
service = ChessService()
server = Server("local-chess", version="0.1.0")
lock = asyncio.Lock()


def tool(name: str, title: str, description: str, properties: dict | None = None,
         required: list[str] | None = None, read_only: bool = False,
         show_ui: bool = False) -> types.Tool:
    return types.Tool(
        name=name,
        title=title,
        description=description,
        inputSchema={
            "type": "object", "properties": properties or {},
            "required": required or [], "additionalProperties": False,
        },
        _meta={"ui": {"resourceUri": RESOURCE_URI}} if show_ui else None,
        annotations=types.ToolAnnotations(readOnlyHint=read_only),
    )


TOOLS = [
    tool("get_game", "Open chess board", "Show the current local chess game, position, legal moves, and PGN. Use this before discussing the game.", read_only=True, show_ui=True),
    tool("play_move", "Play move", "Play a legal White move in SAN (Nf3) or UCI (g1f3) notation. Stockfish automatically replies as Black, and both moves are saved.",
         {"move": {"type": "string", "minLength": 2}}, ["move"]),
    tool("undo_move", "Undo turn", "Undo the player's move and Stockfish's reply."),
    tool("new_game", "Start new game", "Archive the current game and start a new one."),
    tool("analyze_position", "Analyze current position", "Use local Stockfish to evaluate the current game position and show the best move and main line.",
         {"depth": {"type": "integer", "minimum": 1, "maximum": 20}}, read_only=True),
    tool("coach_position", "What's my plan?", "Compare two Stockfish-checked moves, explanations, threats, and expected replies for the current position. Does not play a move.",
         {"depth": {"type": "integer", "minimum": 1, "maximum": 20}}, read_only=True),
]


@server.list_resources()
async def list_resources():
    return [types.Resource(uri=RESOURCE_URI, name="chess-board", mimeType=MIME_TYPE)]


@server.read_resource()
async def read_resource(uri):
    if str(uri) != RESOURCE_URI:
        raise ValueError("Unknown resource URI")
    return [ReadResourceContents(content=BOARD_HTML, mime_type=MIME_TYPE)]


@server.list_tools()
async def list_tools():
    return TOOLS


def run_action(name: str, args: dict) -> dict:
    if name == "get_game":
        return service.snapshot()
    if name == "play_move":
        return service.play_move(args["move"])
    if name == "undo_move":
        return service.undo_move()
    if name == "new_game":
        return service.new_game()
    if name == "analyze_position":
        return {"game": service.snapshot(), "analysis": service.analyze(args.get("depth", 10))}
    if name == "coach_position":
        return service.coach(args.get("depth", 12))
    raise ValueError(f"Unknown tool: {name}")


@server.call_tool()
async def call_tool(name: str, arguments: dict):
    try:
        async with lock:
            result = await asyncio.to_thread(run_action, name, arguments or {})
        return types.CallToolResult(
            content=[types.TextContent(type="text", text=f"{name} succeeded")],
            structuredContent=result,
            isError=False,
        )
    except (ValueError, OSError, chess.engine.EngineError) as exc:
        return types.CallToolResult(
            content=[types.TextContent(type="text", text=str(exc))],
            isError=True,
        )


async def board_page(request: Request):
    return HTMLResponse(BOARD_HTML)


async def api_game(request: Request):
    return JSONResponse(service.snapshot())


async def api_action(request: Request):
    origin = request.headers.get("origin")
    if origin and origin not in ("http://127.0.0.1:8787", "http://localhost:8787"):
        return JSONResponse({"error": "Origin not allowed"}, status_code=403)
    try:
        body = await request.json()
        name = request.path_params["action"]
        if name not in {"play_move", "undo_move", "new_game", "analyze_position", "coach_position"}:
            return JSONResponse({"error": "Unknown action"}, status_code=404)
        async with lock:
            result = await asyncio.to_thread(run_action, name, body)
        return JSONResponse(result)
    except (ValueError, KeyError, OSError, chess.engine.EngineError) as exc:
        return JSONResponse({"error": str(exc)}, status_code=400)


sessions = StreamableHTTPSessionManager(
    app=server,
    json_response=True,
    stateless=True,
    security_settings=TransportSecuritySettings(
        allowed_hosts=["localhost:*", "127.0.0.1:*"],
        allowed_origins=["http://localhost:6274", "http://127.0.0.1:6274"],
    ),
)


@asynccontextmanager
async def lifespan(app):
    async with sessions.run():
        yield


class McpEndpoint:
    async def __call__(self, scope, receive, send):
        await sessions.handle_request(scope, receive, send)


app = CORSMiddleware(
    Starlette(lifespan=lifespan, routes=[
        Route("/", board_page),
        Route("/board", board_page),
        Route("/api/game", api_game),
        Route("/api/{action}", api_action, methods=["POST"]),
        Route("/mcp", McpEndpoint(), methods=["GET", "POST", "DELETE"]),
    ]),
    allow_origins=["http://localhost:6274", "http://127.0.0.1:6274"],
    allow_methods=["GET", "POST", "DELETE", "OPTIONS"],
    allow_headers=["Content-Type", "Mcp-Session-Id", "Mcp-Protocol-Version"],
    expose_headers=["Mcp-Session-Id"],
)


if __name__ == "__main__":
    if os.environ.get("OPEN_CHESS_BROWSER") == "1":
        Timer(1.5, lambda: webbrowser.open("http://127.0.0.1:8787/board")).start()
    uvicorn.run(app, host="127.0.0.1", port=8787)

