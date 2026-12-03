import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:test/test.dart';

void main() {
  late FakeClock clock;
  late RecordingLog log;
  late Logbook logbook;
  late Project web;
  late Project api;

  setUp(() {
    clock = FakeClock(DateTime(2026, 11, 26, 18));
    log = RecordingLog();
    logbook = Logbook(store: InMemoryStore(), clock: clock, log: log);
    web = logbook.createProject('acme/web');
    api = logbook.createProject('acme/api');
  });

  tearDown(() => logbook.dispose());

  TimeEntry book(Project project, int hour, {String? note}) =>
      logbook.createEntry(
        project.id,
        start: DateTime(2026, 11, 26, hour),
        duration: const Duration(hours: 1),
        note: note,
      );

  group('starting the last entry again', () {
    test('starts its project now, with its note', () {
      book(web, 9, note: 'fix login');
      book(api, 11, note: 'write docs');

      final entry = logbook.resume();

      expect(entry.projectId, api.id);
      expect(entry.note, 'write docs');
      expect(entry.isRunning, isTrue);
      expect(entry.start, DateTime(2026, 11, 26, 18));
      expect(logbook.status()!.entry, entry);
    });

    test(
      'takes the entry that starts last, whatever the order it was booked in',
      () {
        book(api, 11);
        book(web, 9);

        expect(logbook.resume().projectId, api.id);
      },
    );

    test('takes the latest start, and the later booked one when they tie', () {
      book(web, 9);
      book(api, 9);

      expect(logbook.resume().projectId, api.id);
    });

    test('does not count the running entry, which is not "last"', () {
      book(api, 9);
      clock.set(DateTime(2026, 11, 26, 12));
      logbook.start(web.id);
      clock.advance(const Duration(hours: 1));
      logbook.stop();
      clock.advance(const Duration(minutes: 5));

      expect(logbook.resume().projectId, web.id);
    });

    test('works again and again, as stopping completes each entry', () {
      book(web, 9);
      logbook.resume();
      clock.advance(const Duration(hours: 1));
      logbook.stop();
      book(api, 20);

      expect(logbook.resume().projectId, api.id);
    });

    test('keeps what runs on the same project as it is', () {
      book(web, 9, note: 'fix login');
      final running = logbook.start(web.id);

      final entry = logbook.resume();

      expect(entry.id, running.id);
      expect(logbook.listEntries(), hasLength(1));
    });

    test('says which entry it started from, by ID', () {
      final last = book(web, 9, note: 'secret note');
      log.clear();

      logbook.resume();

      expect(log.named('tracking_resumed').single.fields, {'entry': last.id});
      expect(log.named('tracking_resumed').single.level, 'info');
      expect(log.named('tracking_started'), hasLength(1));
      expect(log.text, isNot(contains('secret')));
    });
  });

  group('is refused', () {
    test('when there is no entry yet', () {
      expect(() => logbook.resume(), throwsA(isA<NotFoundException>()));
      expect(logbook.status(), isNull);
      expect(log.named('refused').single.fields, {
        'operation': 'resume',
        'kind': 'not_found',
      });
    });

    test('when only a running entry exists', () {
      logbook.start(web.id);

      expect(() => logbook.resume(), throwsA(isA<NotFoundException>()));
    });

    test('when the project of the last entry is archived', () {
      book(web, 9);
      book(api, 11);
      logbook.archiveProject(api.id);

      expect(() => logbook.resume(), throwsA(isA<ConflictException>()));
      expect(logbook.status(), isNull);
    });

    test('with a message that says what is wrong, not just that it failed', () {
      expect(
        () => logbook.resume(),
        throwsA(
          isA<NotFoundException>().having(
            (e) => e.message,
            'message',
            contains('no earlier entry'),
          ),
        ),
      );
    });
  });
}
