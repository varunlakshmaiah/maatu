-- A mode bundles cleanup instructions with the apps and sites that switch it on.
CREATE TABLE modes (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  instructions TEXT NOT NULL DEFAULT '',  -- empty = the standard cleanup
  apps TEXT NOT NULL DEFAULT '',          -- comma-separated app ids and site domains that activate it
  language TEXT NOT NULL DEFAULT '',      -- empty = the client's choice
  model TEXT NOT NULL DEFAULT '',         -- empty = the default cleanup model
  translate TEXT NOT NULL DEFAULT '',     -- '1' = write the result in English
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO modes (name, instructions) VALUES
  ('Mail', 'Format the dictation as an email: a greeting line, short paragraphs, and a sign-off only if the speaker gave one. Remove fillers and false starts. Do not invent names or content.'),
  ('Note', 'Format the dictation as structured notes: a short heading where the topic changes, bullet points for separate items, and action items as a checklist. Remove fillers. Do not add content.');
INSERT INTO modes (name, translate) VALUES ('To English', '1');

CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);

CREATE TABLE notes (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL DEFAULT '',
  content TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Text only, like history: meeting audio is never stored.
CREATE TABLE meetings (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  transcript TEXT NOT NULL DEFAULT '',
  summary TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

ALTER TABLE history ADD COLUMN audio_ms INTEGER;
ALTER TABLE history ADD COLUMN words INTEGER;
ALTER TABLE history ADD COLUMN mode TEXT;
