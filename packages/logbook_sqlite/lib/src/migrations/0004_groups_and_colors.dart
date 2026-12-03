// Migration files are named after their step number, e.g. 0001_initial.
// ignore_for_file: file_names

/// A color per project, a color per group and the manual order of the
/// top-level blocks of the project list. Existing projects get the neutral
/// default color, 0xFF8A8174.
const sql = '''
ALTER TABLE projects ADD COLUMN color INTEGER NOT NULL DEFAULT 0xFF8A8174;

CREATE TABLE group_colors (
  name TEXT PRIMARY KEY,
  color INTEGER NOT NULL
);

CREATE TABLE block_order (
  position INTEGER PRIMARY KEY,
  key TEXT NOT NULL UNIQUE
);
''';
