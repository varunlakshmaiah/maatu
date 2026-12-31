-- People who share one gateway. The holder of AUTH_TOKEN is owner 0 and manages the others;
-- every existing row stays theirs. Tokens are stored as SHA-256 hashes, never in the clear.
CREATE TABLE users (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  token_hash TEXT NOT NULL UNIQUE,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

ALTER TABLE terms ADD COLUMN owner INTEGER NOT NULL DEFAULT 0;
ALTER TABLE history ADD COLUMN owner INTEGER NOT NULL DEFAULT 0;
ALTER TABLE snippets ADD COLUMN owner INTEGER NOT NULL DEFAULT 0;
ALTER TABLE modes ADD COLUMN owner INTEGER NOT NULL DEFAULT 0;
ALTER TABLE notes ADD COLUMN owner INTEGER NOT NULL DEFAULT 0;
ALTER TABLE meetings ADD COLUMN owner INTEGER NOT NULL DEFAULT 0;

-- Settings and per-app styles were keyed by name alone; now by person and name.
CREATE TABLE settings_by_owner (owner INTEGER NOT NULL DEFAULT 0, key TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY (owner, key));
INSERT INTO settings_by_owner (key, value) SELECT key, value FROM settings;
DROP TABLE settings;
ALTER TABLE settings_by_owner RENAME TO settings;

CREATE TABLE app_styles_by_owner (
  owner INTEGER NOT NULL DEFAULT 0,
  app TEXT NOT NULL,
  style TEXT NOT NULL CHECK (style IN ('casual', 'neutral', 'formal', 'code')),
  PRIMARY KEY (owner, app)
);
INSERT INTO app_styles_by_owner (app, style) SELECT app, style FROM app_styles;
DROP TABLE app_styles;
ALTER TABLE app_styles_by_owner RENAME TO app_styles;

-- History is the table that grows: listing, paging, retention and weekly stats all go by owner then id or date.
CREATE INDEX history_owner_id ON history (owner, id);
CREATE INDEX history_owner_created ON history (owner, created_at);
CREATE INDEX terms_owner ON terms (owner);
CREATE INDEX snippets_owner ON snippets (owner);
CREATE INDEX modes_owner ON modes (owner);
CREATE INDEX notes_owner ON notes (owner);
CREATE INDEX meetings_owner ON meetings (owner);
