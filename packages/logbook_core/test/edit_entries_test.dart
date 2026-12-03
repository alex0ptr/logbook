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

  /// Books a completed entry on [web] from [start] to [end].
  TimeEntry track(DateTime start, DateTime end) {
    final now = clock.now();
    clock.set(start);
    logbook.start(web.id);
    clock.set(end);
    final entry = logbook.stop()!;
    clock.set(now);
    return entry;
  }

  group('deleting', () {
    test('a deleted entry is gone from the list and the day', () {
      final keep = track(DateTime(2026, 11, 26, 8), DateTime(2026, 11, 26, 9));
      final entry = track(
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 10),
      );

      logbook.deleteEntry(entry.id);

      expect(logbook.listEntries(), [keep]);
      final day = logbook
          .days(from: DateTime(2026, 11, 26), to: DateTime(2026, 11, 26))
          .single;
      expect(day.total, const Duration(hours: 1));
    });

    test('deleting the running entry discards it', () {
      final running = logbook.start(web.id);

      logbook.deleteEntry(running.id);

      expect(logbook.status(), isNull);
      expect(logbook.listEntries(), isEmpty);
    });

    test('an unknown entry is not found', () {
      expect(() => logbook.deleteEntry(999), throwsA(isA<NotFoundException>()));
    });
  });

  test('every edit and delete is announced as a change', () async {
    final entry = track(DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));
    final changes = <void>[];
    final subscription = logbook.changes.listen(changes.add);

    logbook.updateEntry(entry.id, note: 'x');
    logbook.deleteEntry(entry.id);
    await Future<void>.delayed(Duration.zero);

    expect(changes, hasLength(2));
    await subscription.cancel();
  });

  group('starting with a note', () {
    test('the started entry carries the note, also once completed', () {
      final started = logbook.start(web.id, note: '  fix login ');

      expect(started.note, 'fix login');
      expect(logbook.status()!.entry.note, 'fix login');

      clock.advance(const Duration(hours: 1));
      expect(logbook.stop()!.note, 'fix login');
      expect(logbook.listEntries().single.note, 'fix login');
    });

    test(
      'a project that is already running keeps its entry and takes the note',
      () {
        final first = logbook.start(web.id, note: 'first');

        final again = logbook.start(web.id, note: 'second');

        expect(again.id, first.id);
        expect(again.note, 'second');
        expect(logbook.status()!.entry.note, 'second');
      },
    );

    test('starting the running project without a note changes nothing', () {
      logbook.start(web.id, note: 'first');

      final again = logbook.start(web.id);

      expect(again.note, 'first');
      expect(logbook.status()!.entry.note, 'first');
    });

    test(
      'taking a note for the running project is announced as a change',
      () async {
        logbook.start(web.id);
        final changes = <void>[];
        final subscription = logbook.changes.listen(changes.add);

        logbook.start(web.id, note: 'second');
        logbook.start(web.id, note: 'second');
        logbook.start(web.id);
        await Future<void>.delayed(Duration.zero);

        expect(changes, hasLength(1));
        await subscription.cancel();
      },
    );

    test('an invalid note is rejected and nothing starts', () {
      expect(
        () => logbook.start(web.id, note: 'one\ntwo'),
        throwsA(isA<ValidationException>()),
      );
      expect(logbook.status(), isNull);
    });
  });

  group('changing the project', () {
    test('an entry moves to another project and keeps everything else', () {
      final api = logbook.createProject('acme/api');
      final entry = track(
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 10),
      );
      logbook.updateEntry(entry.id, note: 'fix login');

      final updated = logbook.updateEntry(entry.id, projectId: api.id);

      expect(updated.projectId, api.id);
      expect(updated.start, entry.start);
      expect(updated.end, entry.end);
      expect(updated.note, 'fix login');
      final day = logbook
          .days(from: DateTime(2026, 11, 26), to: DateTime(2026, 11, 26))
          .single;
      expect(day.entries.single.project, api);
    });

    test('the project can change together with the times', () {
      final api = logbook.createProject('acme/api');
      final entry = track(
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 10),
      );

      final updated = logbook.updateEntry(
        entry.id,
        projectId: api.id,
        start: DateTime(2026, 11, 26, 11),
      );

      expect(updated.projectId, api.id);
      expect(updated.start, DateTime(2026, 11, 26, 11));
      expect(updated.end, DateTime(2026, 11, 26, 12));
    });

    test('an unknown project is not found and nothing changes', () {
      final entry = track(
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 10),
      );

      expect(
        () => logbook.updateEntry(
          entry.id,
          projectId: 999,
          start: DateTime(2026, 11, 26, 11),
        ),
        throwsA(isA<NotFoundException>()),
      );
      expect(logbook.listEntries(), [entry]);
    });

    test('the running entry changes its project and keeps running', () {
      final api = logbook.createProject('acme/api');
      final running = logbook.start(web.id);

      logbook.updateEntry(running.id, projectId: api.id);

      expect(logbook.status()!.project, api);
      expect(logbook.status()!.entry.id, running.id);
    });
  });

  group('editing the note of the running entry', () {
    test('the note changes while the entry keeps running', () {
      final running = logbook.start(web.id);

      final updated = logbook.updateEntry(running.id, note: ' fix login ');

      expect(updated.note, 'fix login');
      expect(updated.isRunning, isTrue);
      expect(logbook.status()!.entry.note, 'fix login');

      clock.advance(const Duration(hours: 1));
      expect(logbook.stop()!.note, 'fix login');
    });

    test('a refused duration keeps the note from changing too', () {
      final running = logbook.start(web.id);

      expect(
        () => logbook.updateEntry(
          running.id,
          note: 'x',
          duration: const Duration(hours: 1),
        ),
        throwsA(isA<ValidationException>()),
      );
      expect(logbook.status()!.entry.note, isNull);
    });
  });

  group('editing the note', () {
    test('a note is trimmed and kept with the entry', () {
      final entry = track(
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 10),
      );
      expect(entry.note, isNull);

      final updated = logbook.updateEntry(entry.id, note: '  fix login  ');

      expect(updated.note, 'fix login');
      expect(updated.start, entry.start);
      expect(logbook.listEntries().single.note, 'fix login');
    });

    test('an empty note removes the note', () {
      final entry = track(
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 10),
      );
      logbook.updateEntry(entry.id, note: 'fix login');

      final updated = logbook.updateEntry(entry.id, note: '   ');

      expect(updated.note, isNull);
    });

    test('a note of 256 characters is kept, a longer one is rejected', () {
      final entry = track(
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 10),
      );

      final kept = logbook.updateEntry(entry.id, note: 'a' * 256);
      expect(kept.note, 'a' * 256);

      expect(
        () => logbook.updateEntry(entry.id, note: 'a' * 257),
        throwsA(isA<ValidationException>()),
      );
      expect(logbook.listEntries().single.note, 'a' * 256);
    });

    test('a note with a line break is rejected', () {
      final entry = track(
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 10),
      );

      expect(
        () => logbook.updateEntry(entry.id, note: 'one\ntwo'),
        throwsA(isA<ValidationException>()),
      );
    });

    test('a note survives editing the times', () {
      final entry = track(
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 10),
      );
      logbook.updateEntry(entry.id, note: 'fix login');

      final moved = logbook.updateEntry(
        entry.id,
        start: DateTime(2026, 11, 26, 11),
      );

      expect(moved.note, 'fix login');
    });
  });

  group('editing times', () {
    test('a new start alone moves the entry and keeps its duration', () {
      final entry = track(
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 10, 30),
      );

      final updated = logbook.updateEntry(
        entry.id,
        start: DateTime(2026, 11, 26, 10),
      );

      expect(updated.start, DateTime(2026, 11, 26, 10));
      expect(updated.end, DateTime(2026, 11, 26, 11, 30));
      expect(logbook.listEntries(), [updated]);
    });

    test('a new end alone changes the end and keeps the start', () {
      final entry = track(
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 10, 30),
      );

      final updated = logbook.updateEntry(
        entry.id,
        end: DateTime(2026, 11, 26, 12),
      );

      expect(updated.start, DateTime(2026, 11, 26, 9));
      expect(updated.end, DateTime(2026, 11, 26, 12));
      expect(updated.duration, const Duration(hours: 3));
    });

    test('a new duration alone moves the end and keeps the start', () {
      final entry = track(
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 10, 30),
      );

      final updated = logbook.updateEntry(
        entry.id,
        duration: const Duration(minutes: 45),
      );

      expect(updated.start, DateTime(2026, 11, 26, 9));
      expect(updated.end, DateTime(2026, 11, 26, 9, 45));
    });

    test('two given values are set as given', () {
      final entry = track(
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 10, 30),
      );

      final byEndAndDuration = logbook.updateEntry(
        entry.id,
        end: DateTime(2026, 11, 26, 12),
        duration: const Duration(minutes: 30),
      );
      expect(byEndAndDuration.start, DateTime(2026, 11, 26, 11, 30));
      expect(byEndAndDuration.end, DateTime(2026, 11, 26, 12));

      final byStartAndEnd = logbook.updateEntry(
        entry.id,
        start: DateTime(2026, 11, 26, 8),
        end: DateTime(2026, 11, 26, 8, 20),
      );
      expect(byStartAndEnd.start, DateTime(2026, 11, 26, 8));
      expect(byStartAndEnd.end, DateTime(2026, 11, 26, 8, 20));

      final byStartAndDuration = logbook.updateEntry(
        entry.id,
        start: DateTime(2026, 11, 26, 14),
        duration: const Duration(hours: 2),
      );
      expect(byStartAndDuration.start, DateTime(2026, 11, 26, 14));
      expect(byStartAndDuration.end, DateTime(2026, 11, 26, 16));
    });

    test('all three values are a validation error', () {
      final entry = track(
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 10),
      );

      expect(
        () => logbook.updateEntry(
          entry.id,
          start: DateTime(2026, 11, 26, 8),
          end: DateTime(2026, 11, 26, 9),
          duration: const Duration(hours: 1),
        ),
        throwsA(isA<ValidationException>()),
      );
      expect(logbook.listEntries(), [entry]);
    });

    test('an end at or before the start is rejected and nothing changes', () {
      final entry = track(
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 10),
      );

      for (final end in [
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 8),
      ]) {
        expect(
          () => logbook.updateEntry(entry.id, end: end),
          throwsA(isA<ValidationException>()),
        );
      }
      expect(logbook.listEntries(), [entry]);
    });

    test('an unknown entry is not found', () {
      expect(
        () => logbook.updateEntry(999, start: DateTime(2026, 11, 26, 8)),
        throwsA(isA<NotFoundException>()),
      );
    });
  });

  group('editing the start of the running entry', () {
    late TimeEntry running;

    setUp(() {
      clock.set(DateTime(2026, 11, 26, 9, 0, 10));
      running = logbook.start(web.id);
      clock.set(DateTime(2026, 11, 26, 10));
    });

    test('moves the start, rounded to the minute, and keeps it running', () {
      final updated = logbook.updateEntry(
        running.id,
        start: DateTime(2026, 11, 26, 8, 29, 40),
      );

      expect(updated.start, DateTime(2026, 11, 26, 8, 30));
      expect(updated.isRunning, isTrue);
      expect(logbook.status()!.elapsed, const Duration(hours: 1, minutes: 30));
    });

    test('takes a start up to now but not in the future', () {
      logbook.updateEntry(running.id, start: DateTime(2026, 11, 26, 10));
      expect(logbook.status()!.entry.start, DateTime(2026, 11, 26, 10));

      expect(
        () => logbook.updateEntry(
          running.id,
          start: DateTime(2026, 11, 26, 10, 1),
        ),
        throwsA(isA<ValidationException>()),
      );
      expect(logbook.status()!.entry.start, DateTime(2026, 11, 26, 10));
    });

    test('refuses an end or a duration', () {
      expect(
        () => logbook.updateEntry(running.id, end: DateTime(2026, 11, 26, 10)),
        throwsA(isA<ValidationException>()),
      );
      expect(
        () =>
            logbook.updateEntry(running.id, duration: const Duration(hours: 1)),
        throwsA(isA<ValidationException>()),
      );
      expect(logbook.status()!.entry, running);
    });

    test('a duration under one minute is rejected and nothing changes', () {
      final entry = track(
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 10),
      );

      for (final duration in [
        Duration.zero,
        const Duration(seconds: 29),
        const Duration(minutes: -5),
      ]) {
        expect(
          () => logbook.updateEntry(entry.id, duration: duration),
          throwsA(isA<ValidationException>()),
        );
      }
      expect(logbook.listEntries(), [entry]);
    });
  });
}
