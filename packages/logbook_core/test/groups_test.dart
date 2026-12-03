import 'dart:math';

import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:test/test.dart';

void main() {
  late FakeClock clock;
  late Logbook logbook;

  setUp(() {
    clock = FakeClock(DateTime(2026, 11, 26, 9));
    logbook = Logbook(store: InMemoryStore(), clock: clock, random: Random(7));
  });

  tearDown(() => logbook.dispose());

  /// The block keys as shown, e.g. `acme` for a group, `#web` for a project.
  List<String> shape([List<ProjectBlock>? blocks]) => [
    for (final block in blocks ?? logbook.projectBlocks())
      switch (block) {
        ProjectGroup(:final name) => name,
        UngroupedProject(:final project) => '#${project.name}',
      },
  ];

  group('grouping', () {
    test('only the first slash forms a group', () {
      final api = logbook.createProject('acme/web/api');

      expect(api.group, 'acme');
      expect(api.localName, 'web/api');
      final group = logbook.projectBlocks().single as ProjectGroup;
      expect(group.name, 'acme');
      expect(group.projects, [api]);
    });

    test('a project without a slash is a top-level item of its own', () {
      final solo = logbook.createProject('solo');

      expect(solo.group, isNull);
      expect(solo.localName, 'solo');
      expect(logbook.projectBlocks().single, isA<UngroupedProject>());
    });

    test('projects sharing the prefix are shown together, alphabetically', () {
      logbook.createProject('acme/web');
      logbook.createProject('solo');
      logbook.createProject('acme/Api');
      logbook.createProject('acme/docs');

      final blocks = logbook.projectBlocks();

      expect(shape(blocks), ['acme', '#solo']);
      expect((blocks.first as ProjectGroup).projects.map((p) => p.localName), [
        'Api',
        'docs',
        'web',
      ]);
    });

    test('a group lists only the projects that are shown', () {
      logbook.createProject('acme/web');
      final old = logbook.createProject('acme/old');
      logbook.archiveProject(old.id);

      expect(
        (logbook.projectBlocks().single as ProjectGroup).projects.length,
        1,
      );
      expect(
        (logbook.projectBlocks(includeArchived: true).single as ProjectGroup)
            .projects
            .length,
        2,
      );
    });

    test('a group with only archived projects is hidden', () {
      final old = logbook.createProject('acme/old');
      logbook.createProject('solo');
      logbook.archiveProject(old.id);

      expect(shape(), ['#solo']);
      expect(shape(logbook.projectBlocks(includeArchived: true)), [
        'acme',
        '#solo',
      ]);
    });

    test('a search keeps the matching projects of a group', () {
      logbook.createProject('acme/web');
      logbook.createProject('acme/api');
      logbook.createProject('solo');

      final blocks = logbook.projectBlocks(search: 'api');

      expect(shape(blocks), ['acme']);
      expect((blocks.single as ProjectGroup).projects.single.localName, 'api');
    });
  });

  group('order', () {
    test('new blocks appear at the end', () {
      logbook.createProject('acme/web');
      logbook.createProject('solo');
      logbook.createProject('acme/api');
      logbook.createProject('zeta/site');

      expect(shape(), ['acme', '#solo', 'zeta']);
    });

    test('a block moves before another one or to the end', () {
      logbook.createProject('acme/web');
      logbook.createProject('solo');
      logbook.createProject('zeta/site');

      logbook.moveBlock('group:zeta', before: 'group:acme');
      expect(shape(), ['zeta', 'acme', '#solo']);

      logbook.moveBlock('group:zeta');
      expect(shape(), ['acme', '#solo', 'zeta']);
    });

    test('moving keeps the order of blocks that are not shown', () {
      logbook.createProject('acme/web');
      final old = logbook.createProject('mid/old');
      logbook.createProject('zeta/site');
      logbook.archiveProject(old.id);

      logbook.moveBlock('group:zeta', before: 'group:acme');
      logbook.restoreProject(old.id);

      expect(shape(), ['zeta', 'acme', 'mid']);
    });

    test('restoring a project keeps the position of its block', () {
      logbook.createProject('acme/web');
      final solo = logbook.createProject('solo');
      logbook.createProject('zeta/site');
      logbook.archiveProject(solo.id);
      logbook.createProject('later/one');

      logbook.restoreProject(solo.id);

      expect(shape(), ['acme', '#solo', 'zeta', 'later']);
    });

    test('renaming into an unseen group creates a block at the end', () {
      final web = logbook.createProject('acme/web');
      logbook.createProject('solo');
      logbook.createProject('zeta/site');

      logbook.updateProject(web.id, name: 'new/web');

      expect(shape(), ['#solo', 'zeta', 'new']);
    });

    test('renaming into an existing group joins its block', () {
      logbook.createProject('acme/web');
      final solo = logbook.createProject('solo');
      logbook.createProject('zeta/site');

      logbook.updateProject(solo.id, name: 'zeta/solo');

      expect(shape(), ['acme', 'zeta']);
    });

    test('moving an unknown block fails', () {
      logbook.createProject('acme/web');

      expect(
        () => logbook.moveBlock('nope'),
        throwsA(isA<NotFoundException>()),
      );
      expect(
        () => logbook.moveBlock('group:acme', before: 'nope'),
        throwsA(isA<NotFoundException>()),
      );
    });

    test('moving a block announces the change', () async {
      logbook.createProject('acme/web');
      logbook.createProject('zeta/site');
      final changed = logbook.changes.first;

      logbook.moveBlock('group:zeta', before: 'group:acme');

      await changed;
    });
  });

  group('colors', () {
    test('a new project gets a color from the palette', () {
      final project = logbook.createProject('solo');

      expect(projectPalette, contains(project.color));
    });

    test('projects do not all get the same color', () {
      final colors = {
        for (var i = 0; i < 12; i++) logbook.createProject('p$i').color,
      };

      expect(colors.length, greaterThan(1));
    });

    test('a group gets a color when first needed and keeps it', () {
      logbook.createProject('acme/web');

      final first = (logbook.projectBlocks().single as ProjectGroup).color;
      final second = (logbook.projectBlocks().single as ProjectGroup).color;

      expect(projectPalette, contains(first));
      expect(second, first);
    });

    test('the project color can be changed', () {
      final web = logbook.createProject('acme/web');

      final changed = logbook.setProjectColor(web.id, 0xFF112233);

      expect(changed.color, 0xFF112233);
      expect(logbook.listProjects().single.color, 0xFF112233);
    });

    test('the group color can be changed', () {
      logbook.createProject('acme/web');

      logbook.setGroupColor('acme', 0xFF445566);

      expect(
        (logbook.projectBlocks().single as ProjectGroup).color,
        0xFF445566,
      );
    });

    test('a color of an unknown project or group fails', () {
      expect(
        () => logbook.setProjectColor(99, 0xFF112233),
        throwsA(isA<NotFoundException>()),
      );
      expect(
        () => logbook.setGroupColor('nope', 0xFF112233),
        throwsA(isA<NotFoundException>()),
      );
    });

    test('a color must be opaque RGB', () {
      final web = logbook.createProject('acme/web');

      expect(
        () => logbook.setProjectColor(web.id, -1),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () => logbook.setGroupColor('acme', 0x112233),
        throwsA(isA<ValidationException>()),
      );
    });

    test('a day entry knows the color of its group, if it has one', () {
      final web = logbook.createProject('acme/web');
      final solo = logbook.createProject('solo');
      logbook.setGroupColor('acme', 0xFF445566);
      logbook.setProjectColor(web.id, 0xFF112233);
      logbook.setProjectColor(solo.id, 0xFF778899);
      clock.set(DateTime(2026, 11, 26, 9));
      logbook.start(web.id);
      clock.set(DateTime(2026, 11, 26, 10));
      logbook.start(solo.id);
      clock.set(DateTime(2026, 11, 26, 11));
      logbook.stop();

      final entries = logbook
          .days(from: DateTime(2026, 11, 26), to: DateTime(2026, 11, 26))
          .single
          .entries
          .toList();

      expect(entries[0].groupColor, 0xFF445566);
      expect(entries[0].project.color, 0xFF112233);
      expect(entries[1].groupColor, isNull);
      expect(entries[1].project.color, 0xFF778899);
    });
  });
}
