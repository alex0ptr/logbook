// Migration files are named after their step number, e.g. 0001_initial.
// ignore_for_file: file_names

/// The external IDs of each time entry, as a JSON array of strings in the
/// order they were given. Existing entries have none.
///
/// The core checks the IDs themselves: at most 16, each a string of at most
/// 128 characters. The database only guards against garbage from any other
/// writer: the text must be valid JSON and at most
/// 16 * (2 quotes + 128 * 6) + 15 commas + 2 brackets = 12337 characters
/// long, the worst case being IDs of control characters, which JSON writes
/// as six characters each.
const sql = '''
ALTER TABLE time_entries ADD COLUMN external_ids TEXT NOT NULL DEFAULT '[]'
  CHECK (json_valid(external_ids) AND length(external_ids) <= 12337);
''';
