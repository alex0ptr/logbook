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

  /// Books a completed entry on [project] from [start] to [end].
  TimeEntry track(Project project, DateTime start, DateTime end) {
    final now = clock.now();
    clock.set(start);
    logbook.start(project.id);
    clock.set(end);
    final entry = logbook.stop()!;
    clock.set(now);
    return entry;
  }

  test('groups entries by the day of their start, earliest first', () {
    final monday = track(
      web,
      DateTime(2026, 11, 23, 9),
      DateTime(2026, 11, 23, 10),
    );
    final thursday = track(
      web,
      DateTime(2026, 11, 26, 8),
      DateTime(2026, 11, 26, 8, 30),
    );

    final days = logbook.days(
      from: DateTime(2026, 11, 20),
      to: DateTime(2026, 11, 26),
    );

    expect(days.map((d) => d.date), [
      DateTime(2026, 11, 23),
      DateTime(2026, 11, 26),
    ]);
    expect(days.first.entries.map((e) => e.entry), [monday]);
    expect(days.last.entries.map((e) => e.entry), [thursday]);
    expect(days.first.entries.single.project, web);
  });

  test('orders entries of a day by start, then by end', () {
    final long = track(
      web,
      DateTime(2026, 11, 26, 9),
      DateTime(2026, 11, 26, 11),
    );
    final short = track(
      web,
      DateTime(2026, 11, 26, 9),
      DateTime(2026, 11, 26, 9, 30),
    );
    final early = track(
      web,
      DateTime(2026, 11, 26, 8),
      DateTime(2026, 11, 26, 8, 15),
    );

    final day = logbook
        .days(from: DateTime(2026, 11, 26), to: DateTime(2026, 11, 26))
        .single;

    expect(day.entries.map((e) => e.entry), [early, short, long]);
  });

  test('a day totals its entries, each fully for its start day', () {
    track(web, DateTime(2026, 11, 25, 9), DateTime(2026, 11, 25, 10, 30));
    track(web, DateTime(2026, 11, 25, 23), DateTime(2026, 11, 26, 1, 15));
    track(web, DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 9, 45));

    final days = logbook.days(
      from: DateTime(2026, 11, 25),
      to: DateTime(2026, 11, 26),
    );

    expect(days.map((d) => d.total), [
      const Duration(hours: 3, minutes: 45),
      const Duration(minutes: 45),
    ]);
  });

  test('today is shown even without entries, other empty days are not', () {
    track(web, DateTime(2026, 11, 23, 9), DateTime(2026, 11, 23, 10));

    final days = logbook.days(
      from: DateTime(2026, 11, 20),
      to: DateTime(2026, 11, 26),
    );

    expect(days.map((d) => d.date), [
      DateTime(2026, 11, 23),
      DateTime(2026, 11, 26),
    ]);
    expect(days.last.entries, isEmpty);
    expect(days.last.total, Duration.zero);
    expect(days.map((d) => d.isToday), [false, true]);
  });

  test('today is not shown when it lies outside the range', () {
    expect(
      logbook.days(from: DateTime(2026, 11, 20), to: DateTime(2026, 11, 25)),
      isEmpty,
    );
  });

  group('breaks', () {
    late Project api;

    setUp(() => api = logbook.createProject('acme/api'));

    Day thursday() => logbook
        .days(from: DateTime(2026, 11, 26), to: DateTime(2026, 11, 26))
        .single;

    test('more than one minute between entries is a break', () {
      final before = track(
        web,
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 10),
      );
      final after = track(
        api,
        DateTime(2026, 11, 26, 10, 25),
        DateTime(2026, 11, 26, 11),
      );

      final items = thursday().items;

      expect(items, hasLength(3));
      expect((items[0] as DayEntry).entry, before);
      final shown = items[1] as Break;
      expect(shown.start, DateTime(2026, 11, 26, 10));
      expect(shown.end, DateTime(2026, 11, 26, 10, 25));
      expect(shown.length, const Duration(minutes: 25));
      expect(shown.nextEntryId, after.id);
      expect((items[2] as DayEntry).entry, after);
    });

    test('one minute or none between entries is not a break', () {
      track(web, DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));
      track(api, DateTime(2026, 11, 26, 10, 1), DateTime(2026, 11, 26, 11));
      track(web, DateTime(2026, 11, 26, 11), DateTime(2026, 11, 26, 12));

      expect(thursday().items.whereType<Break>(), isEmpty);
    });

    test('is measured from the latest end of all earlier entries', () {
      track(web, DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 12));
      track(api, DateTime(2026, 11, 26, 10), DateTime(2026, 11, 26, 11));
      track(api, DateTime(2026, 11, 26, 12, 30), DateTime(2026, 11, 26, 13));

      final shown = thursday().items.whereType<Break>().single;

      expect(shown.start, DateTime(2026, 11, 26, 12));
      expect(shown.end, DateTime(2026, 11, 26, 12, 30));
    });

    test('never span a day separator', () {
      track(web, DateTime(2026, 11, 25, 16), DateTime(2026, 11, 25, 17));
      track(web, DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));

      final days = logbook.days(
        from: DateTime(2026, 11, 25),
        to: DateTime(2026, 11, 26),
      );

      expect(days.expand((d) => d.items).whereType<Break>(), isEmpty);
    });

    group('before the running entry', () {
      /// Starts [project] at [start] and keeps it running at 14:00.
      TimeEntry run(Project project, DateTime start) {
        clock.set(start);
        final running = logbook.start(project.id);
        clock.set(DateTime(2026, 11, 26, 14));
        return running;
      }

      test('is measured from the latest end of the entries before it', () {
        final long = track(
          web,
          DateTime(2026, 11, 26, 9),
          DateTime(2026, 11, 26, 12),
        );
        track(api, DateTime(2026, 11, 26, 10), DateTime(2026, 11, 26, 11));
        final running = run(api, DateTime(2026, 11, 26, 12, 14));

        final shown = logbook.breakBeforeRunning()!;

        expect(shown.start, DateTime(2026, 11, 26, 12));
        expect(shown.end, DateTime(2026, 11, 26, 12, 14));
        expect(shown.previousEntryId, long.id);
        expect(shown.nextEntryId, running.id);
      });

      test('is none within a minute, on an overlap or with nothing before', () {
        expect(logbook.breakBeforeRunning(), isNull);

        run(web, DateTime(2026, 11, 26, 9));
        expect(logbook.breakBeforeRunning(), isNull);
        logbook.stop();

        track(api, DateTime(2026, 11, 26, 10), DateTime(2026, 11, 26, 11));
        run(web, DateTime(2026, 11, 26, 11, 1));
        expect(logbook.breakBeforeRunning(), isNull);

        logbook.updateEntry(
          logbook.status()!.entry.id,
          start: DateTime(2026, 11, 26, 10, 30),
        );
        expect(logbook.breakBeforeRunning(), isNull);
      });

      test('ignores entries of an earlier day', () {
        track(web, DateTime(2026, 11, 25, 16), DateTime(2026, 11, 25, 17));
        run(web, DateTime(2026, 11, 26, 9));

        expect(logbook.breakBeforeRunning(), isNull);
      });

      test('closes by starting the running entry earlier', () {
        track(web, DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 12));
        final running = run(api, DateTime(2026, 11, 26, 12, 14));

        logbook.startNextEntryEarlier(running.id);

        final status = logbook.status()!;
        expect(status.entry.id, running.id);
        expect(status.entry.start, DateTime(2026, 11, 26, 12));
        expect(status.entry.isRunning, isTrue);
        expect(status.elapsed, const Duration(hours: 2));
        expect(logbook.breakBeforeRunning(), isNull);
      });

      test('closing fails when no break precedes the running entry', () {
        final running = run(web, DateTime(2026, 11, 26, 9));

        expect(
          () => logbook.startNextEntryEarlier(running.id),
          throwsA(isA<ConflictException>()),
        );
      });
    });

    group('closing', () {
      late TimeEntry long;
      late TimeEntry next;

      setUp(() {
        long = track(
          web,
          DateTime(2026, 11, 26, 9),
          DateTime(2026, 11, 26, 12),
        );
        track(api, DateTime(2026, 11, 26, 10), DateTime(2026, 11, 26, 11));
        next = track(
          api,
          DateTime(2026, 11, 26, 12, 30),
          DateTime(2026, 11, 26, 13),
        );
      });

      test('by extending the entry that holds the latest end', () {
        logbook.extendPreviousEntry(next.id);

        final entries = thursday().entries.map((e) => e.entry).toList();
        expect(entries.first.id, long.id);
        expect(entries.first.end, DateTime(2026, 11, 26, 12, 30));
        expect(entries.last, next);
        expect(thursday().items.whereType<Break>(), isEmpty);
      });

      test('by starting the next entry at that latest end', () {
        logbook.startNextEntryEarlier(next.id);

        final entries = thursday().entries.map((e) => e.entry).toList();
        expect(entries.first, long);
        expect(entries.last.id, next.id);
        expect(entries.last.start, DateTime(2026, 11, 26, 12));
        expect(entries.last.end, DateTime(2026, 11, 26, 13));
        expect(thursday().items.whereType<Break>(), isEmpty);
      });

      test('emits a change', () async {
        var changes = 0;
        logbook.changes.listen((_) => changes++);

        logbook.extendPreviousEntry(next.id);
        logbook.startNextEntryEarlier(
          track(web, DateTime(2026, 11, 26, 14), DateTime(2026, 11, 26, 15)).id,
        );
        await Future<void>(() {});

        expect(changes, 4); // Two for tracking, one per close.
      });

      test('fails for an unknown entry', () {
        expect(
          () => logbook.extendPreviousEntry(999),
          throwsA(isA<NotFoundException>()),
        );
        expect(
          () => logbook.startNextEntryEarlier(999),
          throwsA(isA<NotFoundException>()),
        );
      });

      test('fails when no break precedes the entry', () {
        expect(
          () => logbook.extendPreviousEntry(long.id),
          throwsA(isA<ConflictException>()),
        );
        expect(
          () => logbook.startNextEntryEarlier(long.id),
          throwsA(isA<ConflictException>()),
        );
        expect(thursday().entries.first.entry, long);
      });
    });
  });

  group('warnings', () {
    late Project api;

    setUp(() => api = logbook.createProject('acme/api'));

    List<DayEntry> thursdayEntries() => logbook
        .days(from: DateTime(2026, 11, 26), to: DateTime(2026, 11, 26))
        .single
        .entries
        .toList();

    test('an entry starting before the latest end overlaps it', () {
      track(web, DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));
      track(api, DateTime(2026, 11, 26, 9, 40), DateTime(2026, 11, 26, 11));

      final entries = thursdayEntries();

      expect(entries.first.overlap, isNull);
      final overlap = entries.last.overlap!;
      expect(overlap.length, const Duration(minutes: 20));
      expect(overlap.project, web);
    });

    test('touching entries do not overlap', () {
      track(web, DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));
      track(api, DateTime(2026, 11, 26, 10), DateTime(2026, 11, 26, 11));

      expect(thursdayEntries().map((e) => e.overlap), [null, null]);
    });

    test('an entry inside another overlaps by its whole length', () {
      track(web, DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 12));
      track(api, DateTime(2026, 11, 26, 10), DateTime(2026, 11, 26, 11));

      expect(thursdayEntries().last.overlap!.length, const Duration(hours: 1));
    });

    test('names the project holding the latest end of all earlier ones', () {
      track(web, DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 12));
      track(api, DateTime(2026, 11, 26, 10), DateTime(2026, 11, 26, 11));
      track(api, DateTime(2026, 11, 26, 11, 30), DateTime(2026, 11, 26, 13));

      final overlap = thursdayEntries().last.overlap!;

      expect(overlap.project, web);
      expect(overlap.length, const Duration(minutes: 30));
    });

    test('overlaps leave no phantom break', () {
      track(web, DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 12));
      track(api, DateTime(2026, 11, 26, 10), DateTime(2026, 11, 26, 11));
      track(api, DateTime(2026, 11, 26, 11, 30), DateTime(2026, 11, 26, 12));

      final day = logbook
          .days(from: DateTime(2026, 11, 26), to: DateTime(2026, 11, 26))
          .single;

      expect(day.items.whereType<Break>(), isEmpty);
    });

    test('an entry ending on a later day is a cross-day entry', () {
      track(web, DateTime(2026, 11, 25, 23), DateTime(2026, 11, 26, 1, 15));
      track(web, DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));

      final days = logbook.days(
        from: DateTime(2026, 11, 25),
        to: DateTime(2026, 11, 26),
      );

      expect(days.first.entries.single.endsOnLaterDay, isTrue);
      expect(days.last.entries.single.endsOnLaterDay, isFalse);
    });

    test('an end at exactly midnight does not count', () {
      track(web, DateTime(2026, 11, 25, 23), DateTime(2026, 11, 26));

      final day = logbook
          .days(from: DateTime(2026, 11, 25), to: DateTime(2026, 11, 25))
          .single;

      expect(day.entries.single.endsOnLaterDay, isFalse);
    });

    test('an entry over several days is a cross-day entry', () {
      track(web, DateTime(2026, 11, 24, 9), DateTime(2026, 11, 26, 9));

      final day = logbook
          .days(from: DateTime(2026, 11, 24), to: DateTime(2026, 11, 24))
          .single;

      expect(day.entries.single.endsOnLaterDay, isTrue);
    });
  });

  test('the recent days are the given number of days up to today', () {
    track(web, DateTime(2026, 9, 27, 9), DateTime(2026, 9, 27, 10));
    final oldest = track(
      web,
      DateTime(2026, 9, 28, 9),
      DateTime(2026, 9, 28, 10),
    );

    final days = logbook.recentDays(60);

    expect(days.first.entries.single.entry, oldest);
    expect(days.last.date, DateTime(2026, 11, 26));
  });

  group('the running entry', () {
    test('adds its elapsed whole minutes to the total of its day', () {
      track(web, DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));
      clock.set(DateTime(2026, 11, 26, 11));
      logbook.start(web.id);
      clock.set(DateTime(2026, 11, 26, 11, 42, 50));

      final day = logbook.recentDays(1).single;

      expect(day.total, const Duration(hours: 1, minutes: 42));
      expect(day.entries, hasLength(1));
    });

    test('counts for the day it started on, even without other entries', () {
      clock.set(DateTime(2026, 11, 25, 23, 30));
      logbook.start(web.id);
      clock.set(DateTime(2026, 11, 26, 0, 45));

      final days = logbook.recentDays(2);

      expect(days.map((d) => d.date), [
        DateTime(2026, 11, 25),
        DateTime(2026, 11, 26),
      ]);
      expect(days.map((d) => d.total), [
        const Duration(hours: 1, minutes: 15),
        Duration.zero,
      ]);
    });
  });
}
