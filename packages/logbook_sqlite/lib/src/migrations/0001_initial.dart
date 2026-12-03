// Migration files are named after their step number, e.g. 0001_initial.
// ignore_for_file: file_names

/// Projects and time entries, with at most one running entry.
const sql = '''
CREATE TABLE projects (
  id INTEGER PRIMARY KEY,
  name TEXT NOT NULL
);

CREATE TABLE time_entries (
  id INTEGER PRIMARY KEY,
  project_id INTEGER NOT NULL REFERENCES projects (id),
  start_at INTEGER NOT NULL,
  end_at INTEGER,
  CHECK (start_at % 60 = 0),
  CHECK (end_at IS NULL OR (end_at % 60 = 0 AND end_at > start_at))
);

CREATE UNIQUE INDEX time_entries_one_running
  ON time_entries ((end_at IS NULL)) WHERE end_at IS NULL;

CREATE INDEX time_entries_by_start ON time_entries (start_at, id);
''';
