import 'package:logbook_core/logbook_core.dart';
import 'package:sqlite3/sqlite3.dart';

/// Runs [action] in a transaction on [db] that is rolled back if it throws.
/// Inside an open transaction, [action] simply joins it. A rollback is
/// logged to [log] by the type of the error, never by its message.
T inTransaction<T>(
  Database db,
  T Function() action, {
  LogbookLog log = const NoLog(),
}) {
  if (!db.autocommit) return action();
  db.execute('BEGIN IMMEDIATE');
  try {
    final result = action();
    db.execute('COMMIT');
    return result;
  } catch (error) {
    db.execute('ROLLBACK');
    log.warn('transaction_rolled_back', {
      'error_type': error.runtimeType.toString(),
    });
    rethrow;
  }
}
