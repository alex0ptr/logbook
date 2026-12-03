import 'dart:io';

import 'package:logbook_core/testing.dart';
import 'package:logbook_sqlite/logbook_sqlite.dart';
import 'package:test/test.dart';

import 'store_contract.dart';

void main() {
  storeContract('in-memory fake', InMemoryStore.new);

  storeContract(
    'SQLite',
    SqliteStore.inMemory,
    close: (store) => (store as SqliteStore).close(),
  );

  group('SQLite database file', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('logbook_sqlite'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('keeps its data when reopened', () {
      final path = '${dir.path}/logbook.sqlite';
      final first = SqliteStore.open(path);
      final web = first.insertProject('web');
      final running = first.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 26, 9),
      );
      first.close();

      final second = SqliteStore.open(path);
      addTearDown(second.close);

      expect(second.listProjects(), [web]);
      expect(second.findRunningEntry(), running);
    });

    test('creates missing parent folders', () {
      final store = SqliteStore.open('${dir.path}/a/b/logbook.sqlite');
      addTearDown(store.close);

      expect(store.listProjects(), isEmpty);
    });
  });
}
