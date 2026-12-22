CREATE TABLE chess_sessions (
  id TEXT PRIMARY KEY NOT NULL,
  state_json TEXT NOT NULL,
  revision INTEGER NOT NULL,
  updated_at TEXT NOT NULL
);
--> statement-breakpoint
CREATE TABLE chess_analysis (
  cache_key TEXT PRIMARY KEY NOT NULL,
  result_json TEXT NOT NULL,
  created_at INTEGER NOT NULL
);
