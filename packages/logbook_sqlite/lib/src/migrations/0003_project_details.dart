// Migration files are named after their step number, e.g. 0001_initial.
// ignore_for_file: file_names

/// An optional description, an optional estimate in seconds and the archived
/// state of each project.
const sql = '''
ALTER TABLE projects ADD COLUMN description TEXT;
ALTER TABLE projects ADD COLUMN estimate_seconds INTEGER;
ALTER TABLE projects ADD COLUMN archived INTEGER NOT NULL DEFAULT 0;
''';
