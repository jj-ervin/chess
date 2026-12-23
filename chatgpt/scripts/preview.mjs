import { createServer } from "node:http";
import { DatabaseSync } from "node:sqlite";
import { existsSync, mkdirSync, readFileSync } from "node:fs";
import { spawn } from "node:child_process";
import { Chess } from "chess.js";
import { handleRequest } from "../dist/server/index.js";
import { validateAnalysis } from "../worker/engine.js";

mkdirSync(".local", { recursive: true });
const fresh = !existsSync(".local/preview.sqlite");
const sqlite = new DatabaseSync(".local/preview.sqlite");
if (fresh) sqlite.exec(readFileSync("drizzle/0000_chess.sql", "utf8"));
function statement(sql, args = []) {
  return {
    bind: (...values) => statement(sql, values),
    first: async () => sqlite.prepare(sql).get(...args) || null,
    run: async () => ({
      meta: { changes: sqlite.prepare(sql).run(...args).changes },
    }),
  };
}
const env = { DB: { prepare: (sql) => statement(sql) } };

async function localStockfish(fen, depth) {
  return new Promise((resolve, reject) => {
    const child = spawn(process.execPath, [
      new URL(
        "bin/stockfish-19-lite-single.js",
        import.meta.resolve("stockfish"),
      ).pathname,
    ]);
    let buffer = "",
      line = null,
      settled = false;
    const finish = (error, value) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      child.stdin.end("quit\n");
      error ? reject(error) : resolve(value);
    };
    const timer = setTimeout(() => {
      child.kill();
      finish(new Error("Local Stockfish timed out"));
    }, 20000);
    child.on("error", (error) => finish(error));
    child.on("exit", () => {
      if (!settled) finish(new Error("Local Stockfish stopped"));
    });
    child.stdout.on("data", (chunk) => {
      buffer += chunk.toString();
      let end;
      while ((end = buffer.indexOf("\n")) >= 0) {
        const text = buffer.slice(0, end).trim();
        buffer = buffer.slice(end + 1);
        if (
          text.startsWith("info ") &&
          text.includes(" pv ") &&
          !/lowerbound|upperbound/.test(text)
        )
          line = text;
        if (text.startsWith("bestmove ") && line) {
          const cp = / score cp (-?\d+)/.exec(line),
            mate = / score mate (-?\d+)/.exec(line);
          const perspective = new Chess(fen).turn() === "w" ? 1 : -1;
          try {
            const analysis = validateAnalysis(
              fen,
              {
                success: true,
                bestmove: text,
                continuation: line.split(" pv ")[1],
                evaluation: cp ? (Number(cp[1]) * perspective) / 100 : null,
                mate: mate ? Number(mate[1]) * perspective : null,
              },
              depth,
            );
            analysis.engine = "Stockfish 19 Lite · local development";
            finish(null, analysis);
          } catch (error) {
            finish(error);
          }
        }
      }
    });
    child.stdin.write(
      `uci\nsetoption name Hash value 16\nisready\nposition fen ${fen}\ngo depth ${depth}\n`,
    );
  });
}

const server = createServer(async (req, res) => {
  try {
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const request = new Request(`http://${req.headers.host}${req.url}`, {
      method: req.method,
      headers: req.headers,
      ...(req.method !== "GET" && req.method !== "HEAD"
        ? { body: Buffer.concat(chunks) }
        : {}),
    });
    const response = await handleRequest(request, env, localStockfish);
    res.writeHead(response.status, Object.fromEntries(response.headers));
    res.end(Buffer.from(await response.arrayBuffer()));
  } catch (error) {
    res.writeHead(500, { "Content-Type": "application/json" });
    res.end(JSON.stringify({ error: error.message }));
  }
});
const port = Number(process.env.PORT || 3000);
server.listen(port, "0.0.0.0", () =>
  console.log(`Local: http://localhost:${port}`),
);
