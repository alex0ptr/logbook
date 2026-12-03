// Migration files are named after their step number, e.g. 0001_initial.
// ignore_for_file: file_names

/// An optional one-line note on each time entry.
const sql = '''
ALTER TABLE time_entries ADD COLUMN note TEXT;
''';
