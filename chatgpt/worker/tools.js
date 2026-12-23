const revision = {
  type: "integer",
  minimum: 0,
  description:
    "The revision returned by the most recent get_game or open_board.",
};
const ui = {
  ui: { resourceUri: "ui://chess/board-v2.html" },
  "openai/outputTemplate": "ui://chess/board-v2.html",
};
function tool(
  name,
  title,
  description,
  properties = {},
  required = [],
  readOnlyHint = false,
  view = false,
) {
  return {
    name,
    title,
    description,
    inputSchema: {
      type: "object",
      properties,
      required,
      additionalProperties: false,
    },
    annotations: { readOnlyHint, destructiveHint: false },
    ...(view ? { _meta: ui } : {}),
  };
}
export const tools = [
  {
    ...tool(
      "open_board",
      "Chess board",
      "Open the shared practice board and read the current position, legal moves, game history, and personal strategy notes.",
      {},
      [],
      true,
      true,
    ),
    _meta: {
      ...ui,
      "openai/ui": { entrypoints: [{ type: "global" }, { type: "thread" }] },
    },
  },
  tool(
    "get_game",
    "Read current game",
    "Read the authoritative board, current revision, legal moves, personal playing style, working plan, and learning observations before discussing moves.",
    {},
    [],
    true,
  ),
  tool(
    "analyze_position",
    "Analyze current position",
    "Ask Stockfish for a checked best move and expected replies in the exact current position. Read the returned FEN and White-perspective evaluation before explaining tactics.",
    { revision },
    [],
    true,
    true,
  ),
  tool(
    "test_line",
    "Test a practice line",
    "Legally try proposed SAN or UCI moves and ask Stockfish to analyze the resulting position. Returns a preview and preserves the played game. Use this to test personal strategy ideas before recommending a tactical line.",
    {
      revision,
      moves: {
        type: "array",
        minItems: 1,
        maxItems: 16,
        items: { type: "string" },
      },
    },
    ["revision", "moves"],
    true,
    true,
  ),
  tool(
    "play_move",
    "Play White’s move",
    "Commit a move the user chose. Stockfish replies as Black and the complete turn is saved atomically. Use test_line for hypothetical moves. Requires the latest revision.",
    { revision, move: { type: "string" } },
    ["revision", "move"],
  ),
  tool(
    "undo_turn",
    "Undo a turn",
    "Take back the last White move and Black reply, or a final White move. Strategy notes remain saved.",
    { revision },
    ["revision"],
  ),
  tool(
    "new_game",
    "Start a practice game",
    "Archive the current game and start again as White. Preserve personal style, practice goals, and learning observations.",
    { revision, reply_depth: { type: "integer", enum: [4, 6, 10, 12] } },
    ["revision"],
  ),
  tool(
    "restore_game",
    "Resume a saved game",
    "Resume a game from the archives returned by get_game. The current game is archived first.",
    { revision, game_id: { type: "string" } },
    ["revision", "game_id"],
  ),
  tool(
    "save_strategy",
    "Save personal strategy",
    "Save the user’s playing style, current working plan, practice goals, or a learning observation grounded in the game. Unspecified fields are preserved. Read current notes before revising them.",
    {
      revision,
      style: { type: "string" },
      working_plan: { type: "string" },
      goals: { type: "array", items: { type: "string" } },
      observation: { type: "string" },
    },
    ["revision"],
  ),
];

export const instructions = `Be a conversational chess coach throughout the practice game. Respond to the player's actual question or idea first. Prefer a short exchange focused on one useful idea, with at most one natural follow-up question that helps the player decide. Ask what the player is trying to achieve when their goal is unclear. Build on the existing discussion, their saved style, and the working plan. Explain choices in plain language and readable square names. Keep raw evaluations and long engine lines for requests that need them. Use get_game for authoritative state before discussing the position. Check concrete tactical recommendations with analyze_position or test_line, then explain how the result affects the player's idea. Explore knight incursions, rook activity, and promotion plans when they fit what the player is pursuing. Treat hypothetical lines as experiments. Commit a move only when the user chooses it. Save agreed plans and learning observations with save_strategy so the conversation progresses across games. A legal move is not necessarily a good move. Fetch a new revision when the game changes. Report unavailable engine analysis clearly and state uncertainty where a line does not establish a strategic claim.`;
