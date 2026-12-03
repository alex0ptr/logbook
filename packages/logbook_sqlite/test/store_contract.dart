import 'package:logbook_core/logbook_core.dart';
import 'package:test/test.dart';

/// Behaviour every [LogbookStore] must share, so that the in-memory fake
/// used by the facade tests is faithful to the real store.
void storeContract(
  String name,
  LogbookStore Function() create, {
  void Function(LogbookStore store)? close,
}) {
  group('$name store', () {
    late LogbookStore store;

    setUp(() => store = create());
    tearDown(() => close?.call(store));

    test('lists projects in creation order with distinct IDs', () {
      final web = store.insertProject('acme/web');
      final api = store.insertProject('acme/api');

      expect(store.listProjects(), [web, api]);
      expect(web.id, isNot(api.id));
      expect(store.findProject(api.id), api);
    });

    test('keeps description, estimate and archived state of a project', () {
      final plain = store.insertProject('plain');
      expect(plain.description, isNull);
      expect(plain.estimate, isNull);
      expect(plain.archived, isFalse);

      final web = store.insertProject(
        'acme/web',
        description: 'Relaunch',
        estimate: const Duration(hours: 40, minutes: 30),
      );
      expect(web.description, 'Relaunch');
      expect(store.findProject(web.id), web);
      expect(store.listProjects(), [plain, web]);

      final changed = Project(
        id: web.id,
        name: 'acme/site',
        description: null,
        estimate: const Duration(seconds: 90),
        archived: true,
      );
      store.updateProject(changed);
      expect(store.findProject(web.id), changed);
      expect(store.listProjects(), [plain, changed]);
    });

    test('keeps the color of a project and lets it change', () {
      final plain = store.insertProject('plain');
      final colored = store.insertProject('colored', color: 0xFF112233);

      expect(plain.color, defaultProjectColor);
      expect(store.findProject(colored.id)!.color, 0xFF112233);

      store.updateProject(
        Project(id: colored.id, name: 'colored', color: 0xFF445566),
      );
      expect(store.findProject(colored.id)!.color, 0xFF445566);
    });

    test('keeps the block order, replacing it as a whole', () {
      expect(store.listBlockOrder(), isEmpty);

      store.saveBlockOrder(['group:acme', 'project:3', 'group:zeta']);
      expect(store.listBlockOrder(), ['group:acme', 'project:3', 'group:zeta']);

      store.saveBlockOrder(['project:3']);
      expect(store.listBlockOrder(), ['project:3']);
    });

    test('keeps the color of each group', () {
      expect(store.listGroupColors(), isEmpty);

      store.saveGroupColor('acme', 0xFF112233);
      store.saveGroupColor('zeta', 0xFF445566);
      store.saveGroupColor('acme', 0xFF778899);

      expect(store.listGroupColors(), {'acme': 0xFF778899, 'zeta': 0xFF445566});
    });

    test(
      'keeps no block order or group color of a rolled back transaction',
      () {
        expect(
          () => store.transaction<void>(() {
            store.saveBlockOrder(['group:acme']);
            store.saveGroupColor('acme', 0xFF112233);
            throw StateError('abort');
          }),
          throwsStateError,
        );

        expect(store.listBlockOrder(), isEmpty);
        expect(store.listGroupColors(), isEmpty);
      },
    );

    test('refuses to update an unknown project', () {
      expect(
        () => store.updateProject(const Project(id: 42, name: 'x')),
        throwsStateError,
      );
    });

    test('finds no unknown project', () {
      expect(store.findProject(42), isNull);
    });

    test('keeps the running entry apart from completed entries', () {
      final web = store.insertProject('web');
      final running = store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 26, 9),
      );

      expect(store.findRunningEntry(), running);
      expect(running.isRunning, isTrue);
      expect(store.listCompletedEntries(), isEmpty);
    });

    test('lists completed entries by start, then by ID', () {
      final web = store.insertProject('web');
      final late = store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 26, 14),
        end: DateTime(2026, 11, 26, 15),
      );
      final early = store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 26, 8),
        end: DateTime(2026, 11, 26, 9),
      );
      final alsoEarly = store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 26, 8),
        end: DateTime(2026, 11, 26, 8, 30),
      );

      expect(store.listCompletedEntries(), [early, alsoEarly, late]);
      expect(store.findRunningEntry(), isNull);
    });

    test('lists completed entries starting in a half-open range', () {
      final web = store.insertProject('web');
      store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 25, 23, 59),
        end: DateTime(2026, 11, 26, 0, 30),
      );
      final first = store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 26),
        end: DateTime(2026, 11, 26, 1),
      );
      final last = store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 26, 23, 59),
        end: DateTime(2026, 11, 27, 1),
      );
      store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 27),
        end: DateTime(2026, 11, 27, 1),
      );
      store.insertEntry(projectId: web.id, start: DateTime(2026, 11, 26, 9));

      expect(
        store.listCompletedEntriesStarting(
          from: DateTime(2026, 11, 26),
          to: DateTime(2026, 11, 27),
        ),
        [first, last],
      );
    });

    test('finds running and completed entries by ID', () {
      final web = store.insertProject('web');
      final completed = store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 26, 8),
        end: DateTime(2026, 11, 26, 9),
      );
      final running = store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 26, 9),
      );

      expect(store.findEntry(completed.id), completed);
      expect(store.findEntry(running.id), running);
      expect(store.findEntry(999), isNull);
    });

    test('returns times as the same local moments', () {
      final web = store.insertProject('web');
      final start = DateTime.utc(2026, 11, 26, 8, 15);
      final end = DateTime.utc(2026, 11, 27, 0, 5);

      store.insertEntry(projectId: web.id, start: start, end: end);

      final stored = store.listCompletedEntries().single;
      expect(stored.start.isUtc, isFalse);
      expect(stored.start.isAtSameMomentAs(start), isTrue);
      expect(stored.end!.isAtSameMomentAs(end), isTrue);
    });

    test('updates and deletes entries', () {
      final web = store.insertProject('web');
      final running = store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 26, 9),
      );
      final other = store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 26, 7),
        end: DateTime(2026, 11, 26, 8),
      );

      final completed = running.copyWith(end: DateTime(2026, 11, 26, 10));
      store.updateEntry(completed);
      expect(store.findRunningEntry(), isNull);
      expect(store.listCompletedEntries(), [other, completed]);

      store.deleteEntry(other.id);
      expect(store.listCompletedEntries(), [completed]);
    });

    test('sums the completed time of a project over all its entries', () {
      final web = store.insertProject('web');
      final api = store.insertProject('api');
      expect(store.completedDurationOf(web.id), Duration.zero);

      store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 25, 8),
        end: DateTime(2026, 11, 25, 9),
      );
      // Overlapping entries count twice.
      store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 26, 8, 30),
        end: DateTime(2026, 11, 26, 9, 15),
      );
      store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 26, 9),
        end: DateTime(2026, 11, 26, 9, 20),
      );
      store.insertEntry(
        projectId: api.id,
        start: DateTime(2026, 11, 26, 10),
        end: DateTime(2026, 11, 26, 12),
      );
      // The running entry is not completed.
      store.insertEntry(projectId: web.id, start: DateTime(2026, 11, 26, 13));

      expect(
        store.completedDurationOf(web.id),
        const Duration(hours: 2, minutes: 5),
      );
    });

    test('keeps the note of an entry and lets it be removed', () {
      final web = store.insertProject('web');
      final entry = store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 26, 9),
        end: DateTime(2026, 11, 26, 10),
      );
      expect(entry.note, isNull);

      store.updateEntry(entry.withNote('fix login'));
      expect(store.findEntry(entry.id)!.note, 'fix login');
      expect(store.listCompletedEntries().single.note, 'fix login');

      store.updateEntry(entry.withNote(null));
      expect(store.findEntry(entry.id)!.note, isNull);
    });

    test('keeps the note an entry is inserted with, running or not', () {
      final web = store.insertProject('web');
      final running = store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 26, 9),
        note: 'fix login',
      );

      expect(running.note, 'fix login');
      expect(store.findRunningEntry()!.note, 'fix login');
    });

    test(
      'keeps the external IDs of an entry in order and lets them change',
      () {
        final web = store.insertProject('web');
        final entry = store.insertEntry(
          projectId: web.id,
          start: DateTime(2026, 11, 26, 9),
          end: DateTime(2026, 11, 26, 10),
        );
        expect(entry.externalIds, isEmpty);

        store.updateEntry(entry.withExternalIds(['urn:cal:2', 'urn:cal:1']));
        expect(store.findEntry(entry.id)!.externalIds, [
          'urn:cal:2',
          'urn:cal:1',
        ]);
        expect(store.listCompletedEntries().single.externalIds, [
          'urn:cal:2',
          'urn:cal:1',
        ]);

        store.updateEntry(entry.withExternalIds(const []));
        expect(store.findEntry(entry.id)!.externalIds, isEmpty);
      },
    );

    test(
      'keeps the external IDs an entry is inserted with, running or not',
      () {
        final web = store.insertProject('web');
        final done = store.insertEntry(
          projectId: web.id,
          start: DateTime(2026, 11, 26, 9),
          end: DateTime(2026, 11, 26, 10),
          externalIds: ['a'],
        );
        final running = store.insertEntry(
          projectId: web.id,
          start: DateTime(2026, 11, 26, 11),
          externalIds: ['b', 'c'],
        );

        expect(done.externalIds, ['a']);
        expect(store.findEntry(done.id), done);
        expect(running.externalIds, ['b', 'c']);
        expect(store.findRunningEntry()!.externalIds, ['b', 'c']);
      },
    );

    test('keeps external IDs with quotes, commas and non-ASCII text', () {
      final web = store.insertProject('web');
      final ids = ['a,"b"', 'ü/ß', r'back\slash'];
      final entry = store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 26, 9),
        end: DateTime(2026, 11, 26, 10),
        externalIds: ids,
      );

      expect(store.findEntry(entry.id)!.externalIds, ids);
    });

    test('returns the result of a transaction and keeps its writes', () {
      final project = store.transaction(() => store.insertProject('web'));

      expect(store.listProjects(), [project]);
    });

    test('keeps none of the writes of a transaction that throws', () {
      final web = store.insertProject('web');
      final running = store.insertEntry(
        projectId: web.id,
        start: DateTime(2026, 11, 26, 9),
      );

      expect(
        () => store.transaction<void>(() {
          store.updateEntry(running.copyWith(end: DateTime(2026, 11, 26, 10)));
          store.insertProject('api');
          throw StateError('abort');
        }),
        throwsStateError,
      );

      expect(store.listProjects(), [web]);
      expect(store.findRunningEntry(), running);
      expect(store.listCompletedEntries(), isEmpty);
    });
  });
}
