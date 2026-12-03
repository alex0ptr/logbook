import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:test/test.dart';

void main() {
  late FakeClock clock;
  late Logbook logbook;
  late Project web;

  setUp(() {
    clock = FakeClock(DateTime(2026, 11, 26, 18));
    logbook = Logbook(store: InMemoryStore(), clock: clock);
    web = logbook.createProject('acme/web');
  });

  tearDown(() => logbook.dispose());

  group('creating an entry', () {
    test('from a start and an end', () {
      final entry = logbook.createEntry(
        web.id,
        start: DateTime(2026, 11, 26, 9),
        end: DateTime(2026, 11, 26, 10, 30),
        note: 'fix login',
      );

      expect(entry.projectId, web.id);
      expect(entry.start, DateTime(2026, 11, 26, 9));
      expect(entry.end, DateTime(2026, 11, 26, 10, 30));
      expect(entry.note, 'fix login');
      expect(logbook.listEntries(), [entry]);
    });

    test('from a start and a duration', () {
      final entry = logbook.createEntry(
        web.id,
        start: DateTime(2026, 11, 26, 9),
        duration: const Duration(hours: 1, minutes: 30),
      );

      expect(entry.end, DateTime(2026, 11, 26, 10, 30));
    });

    test('rounds start and end to the nearest minute, half up', () {
      final entry = logbook.createEntry(
        web.id,
        start: DateTime(2026, 11, 26, 9, 0, 29),
        end: DateTime(2026, 11, 26, 10, 0, 30),
      );

      expect(entry.start, DateTime(2026, 11, 26, 9));
      expect(entry.end, DateTime(2026, 11, 26, 10, 1));
    });

    test('rounds a duration to whole minutes', () {
      final entry = logbook.createEntry(
        web.id,
        start: DateTime(2026, 11, 26, 9),
        duration: const Duration(minutes: 5, seconds: 40),
      );

      expect(entry.end, DateTime(2026, 11, 26, 9, 6));
    });

    test('takes a UTC time as the same moment', () {
      final entry = logbook.createEntry(
        web.id,
        start: DateTime.utc(2026, 11, 26, 8),
        duration: const Duration(hours: 1),
      );

      expect(
        entry.start.isAtSameMomentAs(DateTime.utc(2026, 11, 26, 8)),
        isTrue,
      );
    });

    test('trims the note and drops an empty one', () {
      final noted = logbook.createEntry(
        web.id,
        start: DateTime(2026, 11, 26, 9),
        duration: const Duration(hours: 1),
        note: '  fix login  ',
      );
      final blank = logbook.createEntry(
        web.id,
        start: DateTime(2026, 11, 26, 11),
        duration: const Duration(hours: 1),
        note: '   ',
      );

      expect(noted.note, 'fix login');
      expect(blank.note, isNull);
    });

    test('may overlap another entry, which the day view flags', () {
      logbook.createEntry(
        web.id,
        start: DateTime(2026, 11, 26, 9),
        end: DateTime(2026, 11, 26, 11),
      );
      final second = logbook.createEntry(
        web.id,
        start: DateTime(2026, 11, 26, 10),
        end: DateTime(2026, 11, 26, 12),
      );

      final day = logbook
          .days(from: DateTime(2026, 11, 26), to: DateTime(2026, 11, 26))
          .single;
      expect(day.entries.last.entry, second);
      expect(day.entries.last.overlap, isNotNull);
    });

    test('may end on a later day', () {
      final entry = logbook.createEntry(
        web.id,
        start: DateTime(2026, 11, 25, 23),
        end: DateTime(2026, 11, 26, 1),
      );

      final day = logbook
          .days(from: DateTime(2026, 11, 25), to: DateTime(2026, 11, 25))
          .single;
      expect(day.entries.single.entry, entry);
      expect(day.entries.single.endsOnLaterDay, isTrue);
    });

    test('announces the change', () async {
      final changed = logbook.changes.first;

      logbook.createEntry(
        web.id,
        start: DateTime(2026, 11, 26, 9),
        duration: const Duration(hours: 1),
      );

      await changed;
    });

    group('is rejected', () {
      void rejects(String reason, void Function() create, Matcher error) {
        test(reason, () {
          expect(create, throwsA(error));
          expect(logbook.listEntries(), isEmpty);
        });
      }

      rejects(
        'with neither an end nor a duration',
        () => logbook.createEntry(web.id, start: DateTime(2026, 11, 26, 9)),
        isA<ValidationException>(),
      );
      rejects(
        'with both an end and a duration',
        () => logbook.createEntry(
          web.id,
          start: DateTime(2026, 11, 26, 9),
          end: DateTime(2026, 11, 26, 10),
          duration: const Duration(hours: 1),
        ),
        isA<ValidationException>(),
      );
      rejects(
        'with an end at the start',
        () => logbook.createEntry(
          web.id,
          start: DateTime(2026, 11, 26, 9),
          end: DateTime(2026, 11, 26, 9),
        ),
        isA<ValidationException>(),
      );
      rejects(
        'with an end before the start',
        () => logbook.createEntry(
          web.id,
          start: DateTime(2026, 11, 26, 9),
          end: DateTime(2026, 11, 26, 8),
        ),
        isA<ValidationException>(),
      );
      rejects(
        'with a duration under a minute',
        () => logbook.createEntry(
          web.id,
          start: DateTime(2026, 11, 26, 9),
          duration: const Duration(seconds: 29),
        ),
        isA<ValidationException>(),
      );
      rejects(
        'with a note over one line',
        () => logbook.createEntry(
          web.id,
          start: DateTime(2026, 11, 26, 9),
          duration: const Duration(hours: 1),
          note: 'one\ntwo',
        ),
        isA<ValidationException>(),
      );
      rejects(
        'for an unknown project',
        () => logbook.createEntry(
          99,
          start: DateTime(2026, 11, 26, 9),
          duration: const Duration(hours: 1),
        ),
        isA<NotFoundException>(),
      );
    });

    test('is refused for an archived project', () {
      logbook.archiveProject(web.id);

      expect(
        () => logbook.createEntry(
          web.id,
          start: DateTime(2026, 11, 26, 9),
          duration: const Duration(hours: 1),
        ),
        throwsA(isA<ConflictException>()),
      );
    });
  });

  group('listing entries between two times', () {
    late Project api;

    setUp(() {
      api = logbook.createProject('acme/api');
      for (final (project, hour) in [
        (web, 8),
        (api, 10),
        (web, 12),
        (api, 14),
      ]) {
        logbook.createEntry(
          project.id,
          start: DateTime(2026, 11, 26, hour),
          duration: const Duration(hours: 1),
        );
      }
    });

    test('lists the entries starting from the first up to, not including, '
        'the second', () {
      final entries = logbook.entriesBetween(
        from: DateTime(2026, 11, 26, 10),
        to: DateTime(2026, 11, 26, 14),
      );

      expect(entries.map((e) => e.start.hour), [10, 12]);
    });

    test('keeps an entry that starts inside but ends outside the range', () {
      final entries = logbook.entriesBetween(
        from: DateTime(2026, 11, 26, 7),
        to: DateTime(2026, 11, 26, 8, 30),
      );

      expect(entries.single.start.hour, 8);
    });

    test('narrows down to one project', () {
      final entries = logbook.entriesBetween(
        from: DateTime(2026, 11, 26),
        to: DateTime(2026, 11, 27),
        projectId: api.id,
      );

      expect(entries.map((e) => e.projectId).toSet(), {api.id});
      expect(entries, hasLength(2));
    });

    test('leaves out the running entry', () {
      logbook.start(web.id);

      final entries = logbook.entriesBetween(
        from: DateTime(2026, 11, 26),
        to: DateTime(2026, 11, 27),
      );

      expect(entries, hasLength(4));
      expect(entries.any((e) => e.isRunning), isFalse);
    });

    test('is empty for an empty or reversed range', () {
      final at = DateTime(2026, 11, 26, 10);

      expect(logbook.entriesBetween(from: at, to: at), isEmpty);
      expect(
        logbook.entriesBetween(from: DateTime(2026, 11, 27), to: at),
        isEmpty,
      );
    });

    test('fails for an unknown project', () {
      expect(
        () => logbook.entriesBetween(
          from: DateTime(2026, 11, 26),
          to: DateTime(2026, 11, 27),
          projectId: 99,
        ),
        throwsA(isA<NotFoundException>()),
      );
    });
  });
}
