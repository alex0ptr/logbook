import 'dart:convert';
import 'dart:io';

import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:logbook_sqlite/logbook_sqlite.dart';
import 'package:logbook_sqlite/src/migrations/0001_initial.dart' as m0001;
import 'package:logbook_sqlite/src/migrations/0002_entry_note.dart' as m0002;
import 'package:logbook_sqlite/src/migrations/0003_project_details.dart'
    as m0003;
import 'package:logbook_sqlite/src/migrations/0004_groups_and_colors.dart'
    as m0004;
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('logbook_migration'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('a database from the first schema upgrades and keeps its entries', () {
    final path = '${dir.path}/logbook.sqlite';
    final old = sqlite3.open(path)
      ..execute(m0001.sql)
      ..execute("INSERT INTO projects (id, name) VALUES (1, 'web')")
      ..execute(
        'INSERT INTO time_entries (project_id, start_at, end_at) '
        'VALUES (1, 1795683600, 1795687200)',
      );
    old.userVersion = 1;
    old.close();

    final store = SqliteStore.open(path);
    addTearDown(store.close);

    final entry = store.listCompletedEntries().single;
    expect(entry.projectId, 1);
    expect(entry.duration, const Duration(hours: 1));
    expect(entry.note, isNull);

    store.updateEntry(entry.withNote('fix login'));
    expect(store.findEntry(entry.id)!.note, 'fix login');
  });

  test('a database from the second schema keeps its projects', () {
    final path = '${dir.path}/logbook.sqlite';
    final old = sqlite3.open(path)
      ..execute(m0001.sql)
      ..execute(m0002.sql)
      ..execute("INSERT INTO projects (id, name) VALUES (1, 'web')");
    old.userVersion = 2;
    old.close();

    final store = SqliteStore.open(path);
    addTearDown(store.close);

    expect(store.listProjects(), [const Project(id: 1, name: 'web')]);
  });

  test('a database from the third schema keeps its projects, uncolored', () {
    final path = '${dir.path}/logbook.sqlite';
    final old = sqlite3.open(path)
      ..execute(m0001.sql)
      ..execute(m0002.sql)
      ..execute(m0003.sql)
      ..execute(
        "INSERT INTO projects (id, name, description, archived) "
        "VALUES (1, 'acme/web', 'Relaunch', 1)",
      );
    old.userVersion = 3;
    old.close();

    final store = SqliteStore.open(path);
    addTearDown(store.close);

    final project = store.findProject(1)!;
    expect(project.name, 'acme/web');
    expect(project.description, 'Relaunch');
    expect(project.archived, isTrue);
    expect(project.color, defaultProjectColor);
    expect(store.listBlockOrder(), isEmpty);
  });

  test('a database from the fourth schema keeps its entries, without IDs', () {
    final path = '${dir.path}/logbook.sqlite';
    final old = sqlite3.open(path)
      ..execute(m0001.sql)
      ..execute(m0002.sql)
      ..execute(m0003.sql)
      ..execute(m0004.sql)
      ..execute("INSERT INTO projects (id, name) VALUES (1, 'web')")
      ..execute(
        'INSERT INTO time_entries (project_id, start_at, end_at, note) '
        "VALUES (1, 1795683600, 1795687200, 'fix login')",
      );
    old.userVersion = 4;
    old.close();

    final store = SqliteStore.open(path);
    addTearDown(store.close);

    final entry = store.listCompletedEntries().single;
    expect(entry.note, 'fix login');
    expect(entry.externalIds, isEmpty);

    store.updateEntry(entry.withExternalIds(['a']));
    expect(store.findEntry(entry.id)!.externalIds, ['a']);
  });

  group('the database itself refuses an external IDs text that is too long or no JSON', () {
    late Database raw;

    setUp(() {
      final path = '${dir.path}/logbook.sqlite';
      SqliteStore.open(path)
        ..insertProject('web')
        ..close();
      raw = sqlite3.open(path);
    });
    tearDown(() => raw.close());

    void insert(String externalIds) => raw.execute(
      'INSERT INTO time_entries (project_id, start_at, end_at, external_ids) '
      'VALUES (1, 1795683600, 1795687200, ?)',
      [externalIds],
    );

    String ids(int count, int length) =>
        jsonEncode([for (var i = 0; i < count; i++) 'x' * length]);

    test('16 IDs of 128 characters fit', () {
      expect(() => insert(ids(16, 128)), returnsNormally);
    });

    test('16 IDs of 128 characters that all need escaping still fit', () {
      // The worst case: a control character takes six characters as JSON.
      final worst = jsonEncode([for (var i = 0; i < 16; i++) '\u0001' * 128]);
      expect(() => insert(worst), returnsNormally);
    });

    test('a longer text does not', () {
      expect(() => insert(ids(16, 800)), throwsA(isA<SqliteException>()));
    });

    test('something that is not JSON does not', () {
      expect(() => insert('not json'), throwsA(isA<SqliteException>()));
      expect(() => insert('["a"'), throwsA(isA<SqliteException>()));
    });
  });

  test('logs each schema step before and after it is applied', () {
    final log = RecordingLog();

    SqliteStore.open('${dir.path}/logbook.sqlite', log: log).close();

    expect(log.named('migrating').map((e) => e.fields), [
      {'from': 0, 'to': 1},
      {'from': 1, 'to': 2},
      {'from': 2, 'to': 3},
      {'from': 3, 'to': 4},
      {'from': 4, 'to': 5},
    ]);
    expect(log.named('migrated').map((e) => e.fields), [
      {'from': 0, 'to': 1},
      {'from': 1, 'to': 2},
      {'from': 2, 'to': 3},
      {'from': 3, 'to': 4},
      {'from': 4, 'to': 5},
    ]);
    // Each step is announced, then reported, in this order.
    final order = [
      for (final e in log.entries)
        if (e.event == 'migrating' || e.event == 'migrated') e.event,
    ];
    expect(order, [
      'migrating',
      'migrated',
      'migrating',
      'migrated',
      'migrating',
      'migrated',
      'migrating',
      'migrated',
      'migrating',
      'migrated',
    ]);
  });

  test('logs nothing about an up-to-date database', () {
    SqliteStore.open('${dir.path}/logbook.sqlite').close();
    final log = RecordingLog();

    SqliteStore.open('${dir.path}/logbook.sqlite', log: log).close();

    expect(log.named('migrating'), isEmpty);
    expect(log.named('migrated'), isEmpty);
  });
}
