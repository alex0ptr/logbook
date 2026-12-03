import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:test/test.dart';

void main() {
  late FakeClock clock;
  late Logbook logbook;
  late Project web;

  setUp(() {
    clock = FakeClock(DateTime(2026, 11, 26, 9, 0, 0));
    logbook = Logbook(store: InMemoryStore(), clock: clock);
    web = logbook.createProject('acme/web');
  });

  tearDown(() => logbook.dispose());

  test('nothing runs at first', () {
    expect(logbook.status(), isNull);
  });

  test('starting a project makes it the running entry', () {
    logbook.start(web.id);

    final status = logbook.status()!;
    expect(status.project, web);
    expect(status.entry.start, DateTime(2026, 11, 26, 9, 0));
    expect(status.entry.isRunning, isTrue);
  });

  group('the start is rounded to the nearest minute', () {
    for (final (now, expected) in [
      (DateTime(2026, 11, 26, 9, 0, 29), DateTime(2026, 11, 26, 9, 0)),
      (DateTime(2026, 11, 26, 9, 0, 30), DateTime(2026, 11, 26, 9, 1)),
      (DateTime(2026, 11, 26, 9, 0, 59, 999), DateTime(2026, 11, 26, 9, 1)),
      (DateTime(2026, 11, 26, 9, 0, 29, 999), DateTime(2026, 11, 26, 9, 0)),
    ]) {
      test('$now becomes $expected', () {
        clock.set(now);

        logbook.start(web.id);

        expect(logbook.status()!.entry.start, expected);
      });
    }
  });

  test('the elapsed time counts whole minutes since the start', () {
    logbook.start(web.id);

    clock.advance(const Duration(hours: 1, minutes: 7, seconds: 59));

    expect(logbook.status()!.elapsed, const Duration(hours: 1, minutes: 7));
  });

  test('the elapsed time is zero right after a start rounded up', () {
    clock.set(DateTime(2026, 11, 26, 9, 0, 40));

    logbook.start(web.id);

    expect(logbook.status()!.elapsed, Duration.zero);
  });

  test('stopping turns the running entry into a completed time entry', () {
    logbook.start(web.id);
    clock.set(DateTime(2026, 11, 26, 10, 14, 31));

    final entry = logbook.stop();

    expect(logbook.status(), isNull);
    expect(entry, isNotNull);
    expect(logbook.listEntries(), [entry]);
    expect(entry!.projectId, web.id);
    expect(entry.start, DateTime(2026, 11, 26, 9, 0));
    expect(entry.end, DateTime(2026, 11, 26, 10, 15));
  });

  test('stopping drops an entry whose rounded length is zero', () {
    clock.set(DateTime(2026, 11, 26, 9, 0, 10));
    logbook.start(web.id);
    clock.set(DateTime(2026, 11, 26, 9, 0, 29));

    expect(logbook.stop(), isNull);
    expect(logbook.status(), isNull);
    expect(logbook.listEntries(), isEmpty);
  });

  test('stopping when nothing runs does nothing', () {
    expect(logbook.stop(), isNull);
    expect(logbook.listEntries(), isEmpty);
  });

  test('completed entries are listed earliest first', () {
    clock.set(DateTime(2026, 11, 26, 14));
    logbook.start(web.id);
    clock.set(DateTime(2026, 11, 26, 15));
    logbook.stop();
    clock.set(DateTime(2026, 11, 26, 8));
    logbook.start(web.id);
    clock.set(DateTime(2026, 11, 26, 8, 30));
    logbook.stop();

    expect(logbook.listEntries().map((e) => e.start), [
      DateTime(2026, 11, 26, 8),
      DateTime(2026, 11, 26, 14),
    ]);
  });

  group('starting while another project runs', () {
    late Project api;

    setUp(() => api = logbook.createProject('acme/api'));

    test(
      'ends the running entry and starts the new one at the same minute',
      () {
        logbook.start(web.id);
        clock.set(DateTime(2026, 11, 26, 9, 45, 20));

        logbook.start(api.id);

        expect(logbook.listEntries(), [
          isA<TimeEntry>()
              .having((e) => e.projectId, 'projectId', web.id)
              .having((e) => e.end, 'end', DateTime(2026, 11, 26, 9, 45)),
        ]);
        final status = logbook.status()!;
        expect(status.project, api);
        expect(status.entry.start, DateTime(2026, 11, 26, 9, 45));
      },
    );

    test('drops the running entry if its rounded length is zero', () {
      logbook.start(web.id);
      clock.set(DateTime(2026, 11, 26, 9, 0, 20));

      logbook.start(api.id);

      expect(logbook.listEntries(), isEmpty);
      expect(logbook.status()!.project, api);
    });

    test('keeps the running entry if starting the new one fails', () {
      logbook.start(web.id);
      clock.set(DateTime(2026, 11, 26, 10));

      expect(() => logbook.start(999), throwsA(isA<NotFoundException>()));

      expect(logbook.status()!.project, web);
      expect(logbook.listEntries(), isEmpty);
    });
  });

  test('starting the running project again does nothing', () {
    final running = logbook.start(web.id);
    clock.set(DateTime(2026, 11, 26, 10));

    expect(logbook.start(web.id), running);

    expect(logbook.status()!.entry, running);
    expect(logbook.listEntries(), isEmpty);
  });

  test('starting an unknown project fails', () {
    expect(() => logbook.start(999), throwsA(isA<NotFoundException>()));
    expect(logbook.status(), isNull);
  });

  group('the time until the next full minute', () {
    test('is what is left of the current minute', () {
      clock.set(DateTime(2026, 11, 26, 11, 4, 50, 250));

      expect(
        logbook.untilNextMinute(),
        const Duration(seconds: 9, milliseconds: 750),
      );
    });

    test('is a whole minute exactly at a full minute', () {
      clock.set(DateTime(2026, 11, 26, 11, 5));

      expect(logbook.untilNextMinute(), const Duration(minutes: 1));
    });
  });
}
