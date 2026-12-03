import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:test/test.dart';

void main() {
  late FakeClock clock;
  late Logbook logbook;

  setUp(() {
    clock = FakeClock(DateTime(2026, 11, 26, 9));
    logbook = Logbook(store: InMemoryStore(), clock: clock);
  });

  tearDown(() => logbook.dispose());

  test('a created project is listed', () {
    final project = logbook.createProject('acme/web');

    expect(project.name, 'acme/web');
    expect(logbook.listProjects().map((p) => p.name), ['acme/web']);
  });

  group('a project name is rejected', () {
    for (final (reason, name) in [
      ('when empty', ''),
      ('when it contains a space', 'acme web'),
      ('when it contains a tab', 'acme\tweb'),
      ('when it contains a line break', 'acme\nweb'),
      ('when it starts with whitespace', ' acme'),
      ('when it starts with a slash', '/web'),
      ('when it ends with a slash', 'acme/'),
    ]) {
      test(reason, () {
        expect(
          () => logbook.createProject(name),
          throwsA(isA<ValidationException>()),
        );
        expect(logbook.listProjects(), isEmpty);
      });
    }

    test('when another project has the same name ignoring case', () {
      logbook.createProject('ACME/meeting');

      expect(
        () => logbook.createProject('acme/Meeting'),
        throwsA(isA<ConflictException>()),
      );
      expect(logbook.listProjects().map((p) => p.name), ['ACME/meeting']);
    });
  });

  group('a project', () {
    test('has no description or estimate by default', () {
      final project = logbook.createProject('web');

      expect(project.description, isNull);
      expect(project.estimate, isNull);
      expect(project.archived, isFalse);
    });

    test('keeps a trimmed description and an estimate', () {
      final project = logbook.createProject(
        'web',
        description: '  Relaunch  ',
        estimate: const Duration(hours: 40, minutes: 30),
      );

      expect(project.description, 'Relaunch');
      expect(project.estimate, const Duration(hours: 40, minutes: 30));
      expect(logbook.listProjects().single, project);
    });

    test('treats a blank description as none', () {
      expect(
        logbook.createProject('web', description: '  ').description,
        isNull,
      );
    });

    for (final (reason, description) in [
      ('longer than 256 characters', 'x' * 257),
      ('with a line break', 'one\ntwo'),
    ]) {
      test('is rejected with a description $reason', () {
        expect(
          () => logbook.createProject('web', description: description),
          throwsA(isA<ValidationException>()),
        );
        expect(logbook.listProjects(), isEmpty);
      });
    }

    test('accepts a description of exactly 256 characters', () {
      final description = 'x' * 256;

      expect(
        logbook.createProject('web', description: description).description,
        description,
      );
    });

    test('is rejected with a negative estimate', () {
      expect(
        () => logbook.createProject('web', estimate: const Duration(hours: -1)),
        throwsA(isA<ValidationException>()),
      );
    });
  });

  group('updating a project', () {
    late Project web;

    setUp(() => web = logbook.createProject('acme/web'));

    test('renames it and keeps its time entries', () {
      clock.set(DateTime(2026, 11, 26, 9));
      logbook.start(web.id);
      clock.set(DateTime(2026, 11, 26, 10));
      logbook.stop();

      final renamed = logbook.updateProject(web.id, name: 'zeta/site');

      expect(renamed.id, web.id);
      expect(renamed.name, 'zeta/site');
      final day = logbook
          .days(from: DateTime(2026, 11, 26), to: DateTime(2026, 11, 26))
          .single;
      expect(day.entries.single.project.name, 'zeta/site');
    });

    test('lets a name change only its case', () {
      expect(logbook.updateProject(web.id, name: 'ACME/web').name, 'ACME/web');
    });

    test('rejects a name that another project has, ignoring case', () {
      logbook.createProject('acme/api');

      expect(
        () => logbook.updateProject(web.id, name: 'ACME/API'),
        throwsA(isA<ConflictException>()),
      );
      expect(logbook.listProjects().first.name, 'acme/web');
    });

    test('rejects an invalid name', () {
      expect(
        () => logbook.updateProject(web.id, name: 'acme/'),
        throwsA(isA<ValidationException>()),
      );
    });

    test('sets and clears description and estimate independently', () {
      logbook.updateProject(web.id, description: 'Relaunch');
      logbook.updateProject(web.id, estimate: const Duration(hours: 8));
      final both = logbook.listProjects().single;
      expect(both.description, 'Relaunch');
      expect(both.estimate, const Duration(hours: 8));
      expect(both.name, 'acme/web');

      logbook.updateProject(web.id, description: '');
      logbook.updateProject(web.id, estimate: Duration.zero);
      final none = logbook.listProjects().single;
      expect(none.description, isNull);
      expect(none.estimate, isNull);
    });

    test('fails for an unknown project', () {
      expect(
        () => logbook.updateProject(99, name: 'x'),
        throwsA(isA<NotFoundException>()),
      );
    });

    test('announces the change', () async {
      final changed = logbook.changes.first;

      logbook.updateProject(web.id, description: 'Relaunch');

      await changed;
    });
  });

  group('archiving a project', () {
    late Project web;
    late Project api;

    setUp(() {
      web = logbook.createProject('acme/web');
      api = logbook.createProject('acme/api');
    });

    test('hides it unless archived projects are included', () {
      final archived = logbook.archiveProject(api.id);

      expect(archived.archived, isTrue);
      expect(logbook.listProjects().map((p) => p.name), ['acme/web']);
      expect(logbook.listProjects(includeArchived: true).map((p) => p.name), [
        'acme/web',
        'acme/api',
      ]);
    });

    test('is undone by restoring it', () {
      logbook.archiveProject(api.id);

      expect(logbook.restoreProject(api.id).archived, isFalse);
      expect(logbook.listProjects().map((p) => p.name), [
        'acme/web',
        'acme/api',
      ]);
    });

    test('is refused while the project is running', () {
      logbook.start(web.id);

      expect(
        () => logbook.archiveProject(web.id),
        throwsA(isA<ConflictException>()),
      );
      expect(logbook.listProjects().length, 2);
    });

    test('keeps the entries of the project on screen', () {
      clock.set(DateTime(2026, 11, 26, 9));
      logbook.start(api.id);
      clock.set(DateTime(2026, 11, 26, 10));
      logbook.stop();

      logbook.archiveProject(api.id);

      final day = logbook
          .days(from: DateTime(2026, 11, 26), to: DateTime(2026, 11, 26))
          .single;
      expect(day.entries.single.project.name, 'acme/api');
      expect(day.entries.single.project.archived, isTrue);
    });

    test('keeps its name taken', () {
      logbook.archiveProject(api.id);

      expect(
        () => logbook.createProject('ACME/api'),
        throwsA(isA<ConflictException>()),
      );
    });

    test('stops it from being started', () {
      logbook.archiveProject(api.id);

      expect(() => logbook.start(api.id), throwsA(isA<ConflictException>()));
      expect(logbook.status(), isNull);
    });

    test('stops entries from being booked on it', () {
      clock.set(DateTime(2026, 11, 26, 9));
      logbook.start(web.id);
      clock.set(DateTime(2026, 11, 26, 10));
      final entry = logbook.stop()!;
      logbook.archiveProject(api.id);

      expect(
        () => logbook.updateEntry(entry.id, projectId: api.id),
        throwsA(isA<ConflictException>()),
      );
    });

    test('lets an entry on it be edited, even with its own project given', () {
      clock.set(DateTime(2026, 11, 26, 9));
      logbook.start(api.id);
      clock.set(DateTime(2026, 11, 26, 10));
      final entry = logbook.stop()!;
      logbook.archiveProject(api.id);

      final edited = logbook.updateEntry(
        entry.id,
        projectId: api.id,
        note: 'still fine',
      );

      expect(edited.projectId, api.id);
      expect(edited.note, 'still fine');
    });

    test('fails for an unknown project', () {
      expect(
        () => logbook.archiveProject(99),
        throwsA(isA<NotFoundException>()),
      );
      expect(
        () => logbook.restoreProject(99),
        throwsA(isA<NotFoundException>()),
      );
    });
  });

  group('searching projects', () {
    setUp(() {
      logbook.createProject('acme/web', description: 'Relaunch of the shop');
      logbook.createProject('acme/api');
      logbook.createProject('internal/meeting', description: 'Weekly');
      logbook.archiveProject(logbook.createProject('acme/old').id);
    });

    test('matches the name ignoring case', () {
      expect(logbook.listProjects(search: 'ACME').map((p) => p.name), [
        'acme/web',
        'acme/api',
      ]);
    });

    test('matches the description', () {
      expect(logbook.listProjects(search: 'shop').map((p) => p.name), [
        'acme/web',
      ]);
    });

    test('ignores surrounding whitespace and finds nothing for no match', () {
      expect(logbook.listProjects(search: ' weekly ').length, 1);
      expect(logbook.listProjects(search: 'zzz'), isEmpty);
    });

    test('leaves out archived projects unless asked', () {
      expect(logbook.listProjects(search: 'old'), isEmpty);
      expect(
        logbook.listProjects(search: 'old', includeArchived: true).single.name,
        'acme/old',
      );
    });
  });

  group('finding projects by name', () {
    setUp(() {
      logbook.createProject('FS-STEP/REA-1272');
      logbook.createProject('FS-STEP/REA-12720');
      logbook.createProject('notes', description: 'about fs-step/rea-1272');
      logbook.archiveProject(logbook.createProject('old').id);
    });

    List<String> named(List<String> names) => [
      for (final p in logbook.listProjects(names: names)) p.name,
    ];

    test('matches the whole name ignoring case, never the description', () {
      expect(named(['fs-step/rea-1272']), ['FS-STEP/REA-1272']);
    });

    test('includes archived projects', () {
      expect(named(['old']), ['old']);
    });

    test('leaves out names without a project', () {
      expect(named(['nope', 'OLD']), ['old']);
      expect(named(['nope']), isEmpty);
    });

    test('keeps the order of the projects', () {
      expect(named(['old', 'fs-step/rea-12720', 'fs-step/rea-1272']), [
        'FS-STEP/REA-1272',
        'FS-STEP/REA-12720',
        'old',
      ]);
    });

    test('works for the project blocks too', () {
      final blocks = logbook.projectBlocks(names: ['fs-step/rea-12720']);

      expect(blocks.single, isA<ProjectGroup>());
      expect(
        (blocks.single as ProjectGroup).projects.single.name,
        'FS-STEP/REA-12720',
      );
    });

    test('is refused together with search or includeArchived', () {
      expect(
        () => logbook.listProjects(names: ['old'], search: 'old'),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => logbook.listProjects(names: ['old'], includeArchived: true),
        throwsA(isA<ValidationException>()),
      );
    });
  });

  test('a project is found by its ID, archived or not', () {
    final old = logbook.createProject('old');
    logbook.archiveProject(old.id);

    expect(logbook.project(old.id).name, 'old');
    expect(() => logbook.project(99), throwsA(isA<NotFoundException>()));
  });
}
