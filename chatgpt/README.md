# Chess

A private, Sites-hosted chess practice app and MCP plugin for ongoing strategy coaching in ChatGPT. The same authoritative game is visible to the player, the coach, and the engine tools.

The board supports legal touch moves, automatic Stockfish replies as Black, hypothetical lines, undo, archives, and saved strategy notes. “Ask coach” sends the player's own question immediately to the active ChatGPT conversation. Enter submits and Shift Enter keeps a multiline draft. “Coach after each turn” sends a short turn update while preserving unfinished questions. The board opens inline with chat, and engine details are expandable. The coach responds to the player's idea in short exchanges and checks concrete tactical suggestions through the engine tools. Game state, working plans, goals, and learning observations persist in D1.

The initial engine adapter calls StockfishOnline over HTTPS with only a chess position and search depth. No personal strategy notes are sent to that service. Every returned move and continuation is checked against chess.js rules. Engine failures are reported without committing half a turn. The adapter can be replaced independently of the board and MCP tools. This first version relies on that service’s availability and receives FEN-based analysis rather than full-history engine searches.

Run `npm install`, `npm run build`, `npm run validate`, and `node --test test/*.test.mjs`. The build bundles the worker and UI into one ES module and packages D1 migrations. Sites provides private access, database provisioning, and the canonical MCP plugin.

The mobile Flutter work remains in jj-ervin/chess. This hosted app is the active route for the shared in-chat board. It can be used from a phone through ChatGPT.
