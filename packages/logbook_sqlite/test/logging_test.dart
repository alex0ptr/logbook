import 'package:logbook_core/testing.dart';
import 'package:logbook_sqlite/logbook_sqlite.dart';
import 'package:test/test.dart';

void main() {
  late RecordingLog log;
  late SqliteStore store;

  setUp(() {
    log = RecordingLog();
    store = SqliteStore.inMemory(log: log);
  });

  tearDown(() => store.close());

  test('says how the database is set up', () {
    expect(log.named('database_configured').single.level, 'debug');
    expect(log.named('database_configured').single.fields, {
      'journal_mode': 'wal',
      'foreign_keys': true,
    });
  });

  test('says when a transaction is rolled back and why, by type only', () {
    expect(
      () => store.transaction<void>(() {
        store.insertProject('secret/project', description: 'secret text');
        throw StateError('secret reason');
      }),
      throwsStateError,
    );

    final rolledBack = log.named('transaction_rolled_back').single;
    expect(rolledBack.level, 'warn');
    expect(rolledBack.fields, {'error_type': 'StateError'});
    expect(log.text.toLowerCase(), isNot(contains('secret')));
  });

  test('a transaction that commits is quiet', () {
    log.clear();

    store.transaction(() => store.insertProject('web'));

    expect(log.named('transaction_rolled_back'), isEmpty);
  });

  test('says when the block order is replaced, by count', () {
    store.saveBlockOrder(['group:acme', 'project:1', 'group:zeta']);

    expect(log.named('block_order_saved').single.fields, {'count': 3});
    expect(log.named('block_order_saved').single.level, 'debug');
    expect(log.text, isNot(contains('acme')));
  });

  test('says when it is closed', () {
    store.close();

    expect(log.named('database_closed'), hasLength(1));
    // The tear-down closes the database a second time, which is harmless
    // for the test but not worth a second log line.
    store = SqliteStore.inMemory();
  });

  test('never holds what the user wrote', () {
    final web = store.insertProject(
      'secret/project',
      description: 'secret text',
    );
    store.insertEntry(
      projectId: web.id,
      start: DateTime(2026, 11, 26, 9),
      end: DateTime(2026, 11, 26, 10),
      note: 'secret note',
    );
    store.saveGroupColor('secret', 0xFF112233);
    store.saveBlockOrder(['group:secret']);

    expect(log.text.toLowerCase(), isNot(contains('secret')));
  });
}
