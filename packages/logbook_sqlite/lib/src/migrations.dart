import 'package:logbook_core/logbook_core.dart';
import 'package:sqlite3/sqlite3.dart';

import 'migrations/0001_initial.dart' as m0001;
import 'migrations/0002_entry_note.dart' as m0002;
import 'migrations/0003_project_details.dart' as m0003;
import 'migrations/0004_groups_and_colors.dart' as m0004;
import 'migrations/0005_entry_external_ids.dart' as m0005;
import 'transaction.dart';

/// The schema steps, in order. Each lives in its own file in `migrations/`,
/// named `NNNN_<what>.dart` and holding its SQL in `sql`; the leading number
/// needs `// ignore_for_file: file_names`. Step `NNNN` brings the database to
/// `PRAGMA user_version = NNNN`. Never change a released step: add a new file
/// and list it here.
const _steps = <String>[m0001.sql, m0002.sql, m0003.sql, m0004.sql, m0005.sql];

/// Brings [db] to the latest schema, each step in its own transaction.
/// Each step is logged before it runs and again once it is committed, with
/// the schema version before and after it; a step that fails is logged as an
/// error and the database stays at the version before it.
void migrate(Database db, {LogbookLog log = const NoLog()}) {
  for (var version = db.userVersion; version < _steps.length; version++) {
    final step = {'from': version, 'to': version + 1};
    log.info('migrating', step);
    try {
      inTransaction(db, () {
        db.execute(_steps[version]);
        db.userVersion = version + 1;
      }, log: log);
    } catch (_) {
      log.error('migration_failed', step);
      rethrow;
    }
    log.info('migrated', step);
  }
}
