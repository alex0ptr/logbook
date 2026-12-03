import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:test/test.dart';

void main() {
  late FakeClock clock;
  late Logbook logbook;
  late Project web;
  late Project api;

  setUp(() {
    clock = FakeClock(DateTime(2026, 11, 26, 8));
    logbook = Logbook(store: InMemoryStore(), clock: clock);
    web = logbook.createProject(
      'acme/web',
      estimate: const Duration(hours: 10),
    );
    api = logbook.createProject('acme/api');
  });

  tearDown(() => logbook.dispose());

  void track(Project project, DateTime start, DateTime end) {
    clock.set(start);
    logbook.start(project.id);
    clock.set(end);
    logbook.stop();
  }

  test('used time is the sum of all entries of the project', () {
    track(web, DateTime(2026, 11, 24, 9), DateTime(2026, 11, 24, 10));
    track(web, DateTime(2026, 11, 25, 9), DateTime(2026, 11, 25, 9, 30));
    track(api, DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 12));

    final usage = logbook.usage(web.id)!;

    expect(usage.used, const Duration(hours: 1, minutes: 30));
    expect(usage.estimate, const Duration(hours: 10));
    expect(usage.percent, 15);
    expect(usage.isOverrun, isFalse);
  });

  test('overlaps are counted twice', () {
    track(web, DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 11));
    track(web, DateTime(2026, 11, 26, 10), DateTime(2026, 11, 26, 12));

    expect(logbook.usage(web.id)!.used, const Duration(hours: 4));
  });

  test('the running entry counts, in whole minutes', () {
    track(web, DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));
    clock.set(DateTime(2026, 11, 26, 11));
    logbook.start(web.id);

    clock.set(DateTime(2026, 11, 26, 11, 30, 40));
    expect(logbook.usage(web.id)!.used, const Duration(hours: 1, minutes: 30));

    clock.set(DateTime(2026, 11, 26, 12, 15));
    expect(logbook.usage(web.id)!.used, const Duration(hours: 2, minutes: 15));
  });

  test('the running entry of another project does not count', () {
    clock.set(DateTime(2026, 11, 26, 9));
    logbook.start(api.id);
    clock.set(DateTime(2026, 11, 26, 11));

    expect(logbook.usage(web.id)!.used, Duration.zero);
  });

  test('an overrun is flagged and shows the percent beyond one hundred', () {
    track(web, DateTime(2026, 11, 26, 8), DateTime(2026, 11, 26, 20));

    final usage = logbook.usage(web.id)!;

    expect(usage.used, const Duration(hours: 12));
    expect(usage.isOverrun, isTrue);
    expect(usage.percent, 120);
  });

  test('exactly the estimate is not an overrun', () {
    track(web, DateTime(2026, 11, 26, 8), DateTime(2026, 11, 26, 18));

    expect(logbook.usage(web.id)!.isOverrun, isFalse);
    expect(logbook.usage(web.id)!.percent, 100);
  });

  test('a project without an estimate has no usage', () {
    track(api, DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));

    expect(logbook.usage(api.id), isNull);
  });

  test('an unknown project fails', () {
    expect(() => logbook.usage(99), throwsA(isA<NotFoundException>()));
  });

  test('a changed estimate changes the usage at once', () {
    track(web, DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 11));

    logbook.updateProject(web.id, estimate: const Duration(hours: 4));

    expect(logbook.usage(web.id)!.percent, 50);
  });
}
