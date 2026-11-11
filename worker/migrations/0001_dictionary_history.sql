CREATE TABLE terms (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  spoken TEXT NOT NULL,
  written TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Text only. Audio is never stored.
CREATE TABLE history (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  raw TEXT NOT NULL,
  text TEXT NOT NULL,
  language TEXT,
  provider TEXT,
  app TEXT,
  device TEXT,
  duration_ms INTEGER
);
