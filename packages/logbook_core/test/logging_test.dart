import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:test/test.dart';

void main() {
  late FakeClock clock;
  late RecordingLog log;
  late Logbook logbook;

  setUp(() {
    clock = FakeClock(DateTime(2026, 11, 26, 9));
    log = RecordingLog();
    logbook = Logbook(store: InMemoryStore(), clock: clock, log: log);
  });

  tearDown(() => logbook.dispose());

  /// The fields of the one event called [event]; fails if there is not
  /// exactly one.
  Map<String, Object> only(String event) {
    final found = log.named(event);
    expect(found, hasLength(1), reason: '$event in:\n${log.text}');
    return found.single.fields;
  }

  group('a domain change is logged by IDs', () {
    test('creating a project', () {
      final web = logbook.createProject('acme/web');

      expect(only('project_created'), {'project': web.id});
      expect(log.named('project_created').single.level, 'info');
    });

    test(
      'updating a project names the fields that changed, not their values',
      () {
        final web = logbook.createProject('acme/web');

        logbook.updateProject(
          web.id,
          name: 'acme/site',
          estimate: const Duration(hours: 4),
        );

        expect(only('project_updated'), {
          'project': web.id,
          'changed': 'name,estimate',
        });
      },
    );

    test('archiving and restoring a project', () {
      final web = logbook.createProject('acme/web');

      logbook.archiveProject(web.id);
      expect(only('project_archived'), {'project': web.id});

      logbook.restoreProject(web.id);
      expect(only('project_restored'), {'project': web.id});
    });

    test('archiving an archived project changes nothing and logs nothing', () {
      final web = logbook.createProject('acme/web');
      logbook.archiveProject(web.id);
      log.clear();

      logbook.archiveProject(web.id);

      expect(log.named('project_archived'), isEmpty);
    });

    test('setting colors', () {
      final web = logbook.createProject('acme/web');

      logbook.setProjectColor(web.id, 0xFF112233);
      logbook.setGroupColor('acme', 0xFF445566);

      expect(only('project_color_set'), {'project': web.id});
      expect(log.named('group_color_set'), hasLength(1));
    });

    test('moving a block tells where it went', () {
      logbook.createProject('acme/web');
      logbook.createProject('solo');
      logbook.createProject('zeta/site');

      logbook.moveBlock('group:zeta', before: 'group:acme');

      expect(only('block_moved'), {'from': 2, 'to': 0});
    });

    test('creating, updating and deleting an entry', () {
      final web = logbook.createProject('acme/web');

      final entry = logbook.createEntry(
        web.id,
        start: DateTime(2026, 11, 26, 9),
        duration: const Duration(hours: 1, minutes: 30),
        note: 'secret note',
      );
      expect(only('entry_created'), {
        'entry': entry.id,
        'project': web.id,
        'duration_s': 5400,
      });

      logbook.updateEntry(
        entry.id,
        start: DateTime(2026, 11, 26, 10),
        note: 'x',
      );
      expect(only('entry_updated'), {
        'entry': entry.id,
        'changed': 'start,note',
      });

      logbook.deleteEntry(entry.id);
      expect(only('entry_deleted'), {'entry': entry.id, 'running': false});
    });

    test('closing a break says how and how long', () {
      final web = logbook.createProject('acme/web');
      final first = logbook.createEntry(
        web.id,
        start: DateTime(2026, 11, 26, 9),
        end: DateTime(2026, 11, 26, 10),
      );
      final second = logbook.createEntry(
        web.id,
        start: DateTime(2026, 11, 26, 10, 30),
        end: DateTime(2026, 11, 26, 11),
      );

      logbook.extendPreviousEntry(second.id);

      expect(only('break_closed'), {
        'entry': first.id,
        'neighbor': second.id,
        'by': 'extend_previous',
        'minutes': 30,
      });
    });
  });

  group('tracking', () {
    late Project web;
    late Project api;

    setUp(() {
      web = logbook.createProject('acme/web');
      api = logbook.createProject('acme/api');
      log.clear();
    });

    test('starting and stopping', () {
      final started = logbook.start(web.id);
      expect(only('tracking_started'), {
        'project': web.id,
        'entry': started.id,
      });

      clock.advance(const Duration(minutes: 45));
      logbook.stop();
      expect(only('tracking_stopped'), {
        'entry': started.id,
        'duration_s': 2700,
        'reason': 'stopped',
      });
    });

    test('starting another project says that it ended the running entry', () {
      final first = logbook.start(web.id);
      clock.advance(const Duration(hours: 1));

      final second = logbook.start(api.id);

      expect(only('tracking_stopped'), {
        'entry': first.id,
        'duration_s': 3600,
        'reason': 'other_project_started',
      });
      expect(log.named('tracking_started').last.fields, {
        'project': api.id,
        'entry': second.id,
      });
    });

    test('an entry that is too short is dropped and says so', () {
      final entry = logbook.start(web.id);
      clock.advance(const Duration(seconds: 20));

      logbook.stop();

      expect(only('entry_dropped'), {
        'entry': entry.id,
        'reason': 'under_half_a_minute',
      });
      expect(log.named('tracking_stopped'), isEmpty);
    });

    test('starting the running project again is a quiet no-op at debug', () {
      final entry = logbook.start(web.id);
      log.clear();

      logbook.start(web.id);

      expect(log.named('tracking_started'), isEmpty);
      expect(log.named('tracking_continued').single.level, 'debug');
      expect(log.named('tracking_continued').single.fields, {
        'entry': entry.id,
        'note_replaced': false,
      });
    });

    test('a new note on the running project is a change', () {
      final entry = logbook.start(web.id);
      log.clear();

      logbook.start(web.id, note: 'now with a note');

      expect(only('tracking_continued'), {
        'entry': entry.id,
        'note_replaced': true,
      });
    });

    test('the rule that was applied to the times of an entry is logged', () {
      final entry = logbook.createEntry(
        web.id,
        start: DateTime(2026, 11, 26, 9),
        end: DateTime(2026, 11, 26, 10),
      );
      log.clear();

      logbook.updateEntry(entry.id, start: DateTime(2026, 11, 26, 11));
      logbook.updateEntry(entry.id, end: DateTime(2026, 11, 26, 13));
      logbook.updateEntry(entry.id, duration: const Duration(hours: 1));

      expect(log.named('entry_times_applied').map((e) => e.fields['rule']), [
        'start_keeps_duration',
        'end_changes_length',
        'duration_moves_end',
      ]);
      expect(
        log.named('entry_times_applied').every((e) => e.level == 'debug'),
        isTrue,
      );
    });
  });

  group('a refusal is a warning without the message', () {
    late Project web;

    setUp(() {
      web = logbook.createProject('secret/project');
      log.clear();
    });

    test('conflict', () {
      logbook.archiveProject(web.id);
      log.clear();

      expect(() => logbook.start(web.id), throwsA(isA<ConflictException>()));

      expect(only('refused'), {'operation': 'start', 'kind': 'conflict'});
      expect(log.named('refused').single.level, 'warn');
    });

    test('validation', () {
      expect(
        () => logbook.createProject('has space'),
        throwsA(isA<ValidationException>()),
      );

      expect(only('refused'), {
        'operation': 'create_project',
        'kind': 'validation',
      });
    });

    test('not found', () {
      expect(() => logbook.deleteEntry(99), throwsA(isA<NotFoundException>()));

      expect(only('refused'), {
        'operation': 'delete_entry',
        'kind': 'not_found',
      });
    });

    test('the log never holds the message, which can name a project', () {
      expect(
        () => logbook.createProject('SECRET/PROJECT'),
        throwsA(isA<ConflictException>()),
      );

      expect(log.text.toLowerCase(), isNot(contains('secret')));
    });
  });

  group('the project list', () {
    test('new blocks and group colors are logged when they appear', () {
      logbook.createProject('acme/web');
      logbook.createProject('solo');

      expect(log.named('blocks_added').map((e) => e.fields['count']), [1, 1]);
      expect(log.named('group_color_assigned'), hasLength(1));
      expect(
        log.named('blocks_added').every((e) => e.level == 'debug'),
        isTrue,
      );
    });

    test('renaming a project out of its group drops the group block', () {
      final web = logbook.createProject('acme/web');
      log.clear();

      logbook.updateProject(web.id, name: 'solo');

      expect(only('blocks_removed'), {'count': 1});
    });

    test(
      'listing, building blocks and computing usage are logged at debug',
      () {
        final web = logbook.createProject(
          'acme/web',
          estimate: const Duration(hours: 4),
        );
        logbook.createEntry(
          web.id,
          start: DateTime(2026, 11, 26, 9),
          duration: const Duration(hours: 1),
        );
        log.clear();

        logbook.entriesBetween(
          from: DateTime(2026, 11, 26),
          to: DateTime(2026, 11, 27),
          projectId: web.id,
        );
        logbook.projectBlocks();
        logbook.usage(web.id);

        expect(only('entries_listed'), {'count': 1, 'one_project': true});
        expect(only('blocks_built'), {'blocks': 1, 'projects': 1});
        expect(only('usage_computed'), {'project': web.id, 'used_s': 3600});
        expect(log.entries.every((e) => e.level == 'debug'), isTrue);
      },
    );

    test('building the days is logged at debug', () {
      final web = logbook.createProject('acme/web');
      logbook.createEntry(
        web.id,
        start: DateTime(2026, 11, 26, 9),
        duration: const Duration(hours: 1),
      );
      log.clear();

      logbook.days(from: DateTime(2026, 11, 26), to: DateTime(2026, 11, 26));

      expect(only('days_built'), {'days': 1, 'entries': 1});
      expect(log.named('days_built').single.level, 'debug');
    });
  });

  test('free text the user wrote never reaches the log', () {
    final web = logbook.createProject(
      'secret-customer/secret-project',
      description: 'secret description',
      estimate: const Duration(hours: 8),
    );
    logbook.updateProject(web.id, description: 'another secret');
    logbook.start(web.id, note: 'secret note');
    clock.advance(const Duration(minutes: 30));
    logbook.updateEntry(logbook.status()!.entry.id, note: 'secret edit');
    logbook.stop();
    logbook.createEntry(
      web.id,
      start: DateTime(2026, 11, 26, 12),
      duration: const Duration(hours: 1),
      note: 'secret entry note',
    );
    logbook.setGroupColor('secret-customer', 0xFF445566);
    logbook.archiveProject(web.id);

    expect(log.text.toLowerCase(), isNot(contains('secret')));
    expect(log.entries, isNotEmpty);
  });

  test('a logbook without a log works as before', () {
    final quiet = Logbook(store: InMemoryStore(), clock: clock);
    addTearDown(quiet.dispose);

    expect(quiet.createProject('web').name, 'web');
  });
}
