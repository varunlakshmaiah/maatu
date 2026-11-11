CREATE TABLE snippets (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  "trigger" TEXT NOT NULL,
  content TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE app_styles (
  app TEXT PRIMARY KEY,
  style TEXT NOT NULL CHECK (style IN ('casual', 'neutral', 'formal', 'code'))
);
