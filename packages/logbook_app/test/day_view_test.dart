import 'package:flutter_test/flutter_test.dart';
import 'package:logbook_app/src/app.dart';
import 'package:logbook_app/src/theme.dart';
import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late FakeClock clock;
  late Logbook logbook;
  late Project web;

  setUp(() {
    clock = FakeClock(DateTime(2026, 11, 26, 18));
    logbook = Logbook(store: InMemoryStore(), clock: clock);
    web = logbook.createProject('web');
  });

  tearDown(() => logbook.dispose());

  TimeEntry track(DateTime start, DateTime end, {Project? project}) {
    final now = clock.now();
    clock.set(start);
    logbook.start((project ?? web).id);
    clock.set(end);
    final entry = logbook.stop()!;
    clock.set(now);
    return entry;
  }

  Future<void> showApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(LogbookApp(logbook: logbook));
    await tester.pumpAndSettle();
  }

  Finder inEntries(Finder finder) =>
      find.descendant(of: find.byKey(const Key('entries')), matching: finder);

  testWidgets('today is shown with its total even without entries', (
    tester,
  ) async {
    await showApp(tester);

    expect(inEntries(find.text('Thu, 26 Nov 2026 · Today')), findsOneWidget);
    expect(inEntries(find.text('0 min tracked')), findsOneWidget);
    expect(inEntries(find.text('Nothing tracked yet.')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('days show their date and total, breaks their length', (
    tester,
  ) async {
    track(DateTime(2026, 11, 25, 9), DateTime(2026, 11, 25, 10, 5));
    track(DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));
    track(DateTime(2026, 11, 26, 10, 25), DateTime(2026, 11, 26, 11));
    await showApp(tester);

    expect(inEntries(find.text('Wed, 25 Nov 2026')), findsOneWidget);
    expect(inEntries(find.text('1 h 05 min tracked')), findsOneWidget);
    expect(inEntries(find.text('1 h 35 min tracked')), findsOneWidget);
    expect(inEntries(find.text('25 min break')), findsOneWidget);
    expect(inEntries(find.text('10:00 – 10:25')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('closing a break reaches the core', (tester) async {
    final first = track(DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));
    final second = track(
      DateTime(2026, 11, 26, 10, 25),
      DateTime(2026, 11, 26, 11),
    );
    track(DateTime(2026, 11, 26, 11, 30), DateTime(2026, 11, 26, 12));
    await showApp(tester);

    await tester.tap(find.text('Extend previous').first);
    await tester.pump();
    final entries = logbook.listEntries();
    expect(entries[0].id, first.id);
    expect(entries[0].end, DateTime(2026, 11, 26, 10, 25));

    await tester.tap(find.text('Start next earlier'));
    await tester.pump();
    expect(logbook.listEntries()[2].start, DateTime(2026, 11, 26, 11));
    expect(logbook.listEntries()[1], second);
    expect(inEntries(find.textContaining('break')), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('"Load earlier" adds the previous 60 days', (tester) async {
    track(DateTime(2026, 9, 1, 9), DateTime(2026, 9, 1, 10));
    await showApp(tester);
    expect(inEntries(find.text('Tue, 1 Sep 2026')), findsNothing);

    await tester.drag(find.byKey(const Key('entries')), const Offset(0, 2000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load earlier'));
    await tester.pumpAndSettle();

    expect(inEntries(find.text('Tue, 1 Sep 2026')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the list starts at the bottom and follows new entries', (
    tester,
  ) async {
    for (var day = 1; day <= 25; day++) {
      track(DateTime(2026, 11, day, 9), DateTime(2026, 11, day, 10));
    }
    await showApp(tester);
    expect(inEntries(find.text('Thu, 26 Nov 2026 · Today')), findsOneWidget);
    expect(inEntries(find.text('Sun, 1 Nov 2026')), findsNothing);

    await tester.drag(find.byKey(const Key('entries')), const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(inEntries(find.text('Thu, 26 Nov 2026 · Today')), findsNothing);

    clock.set(DateTime(2026, 11, 26, 17));
    logbook.start(web.id);
    clock.set(DateTime(2026, 11, 26, 17, 42));
    logbook.stop();
    await tester.pumpAndSettle();

    expect(inEntries(find.text('17:00')), findsOneWidget);
    expect(inEntries(find.text('17:42')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a new day appears at midnight without any change', (
    tester,
  ) async {
    clock.set(DateTime(2026, 11, 26, 23, 59, 30));
    await showApp(tester);

    clock.set(DateTime(2026, 11, 27));
    await tester.pump(const Duration(seconds: 30));

    expect(inEntries(find.text('Fri, 27 Nov 2026 · Today')), findsOneWidget);
    expect(inEntries(find.text('Thu, 26 Nov 2026 · Today')), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the total counts the running entry and ticks each minute', (
    tester,
  ) async {
    track(DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));
    clock.set(DateTime(2026, 11, 26, 11, 0, 10));
    logbook.start(web.id);
    clock.set(DateTime(2026, 11, 26, 11, 4, 50));
    await showApp(tester);
    expect(inEntries(find.text('1 h 04 min tracked')), findsOneWidget);

    clock.set(DateTime(2026, 11, 26, 11, 5));
    await tester.pump(const Duration(seconds: 10));

    expect(inEntries(find.text('1 h 05 min tracked')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a long timeline starts exactly at the bottom', (tester) async {
    for (var day = 0; day < 60; day++) {
      for (var hour = 8; hour < 16; hour++) {
        final start = DateTime(2026, 9, 28 + day, hour);
        track(start, start.add(const Duration(minutes: 40)));
      }
    }
    await showApp(tester);

    final position = tester
        .state<ScrollableState>(inEntries(find.byType(Scrollable)).first)
        .position;
    expect(position.pixels, position.maxScrollExtent);
    expect(inEntries(find.text('15:40')), findsWidgets);
    expect(inEntries(find.text('Thu, 26 Nov 2026 · Today')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the totals are right again as soon as the app is back', (
    tester,
  ) async {
    clock.set(DateTime(2026, 11, 26, 11, 0, 10));
    logbook.start(web.id);
    await showApp(tester);
    expect(inEntries(find.text('0 min tracked')), findsOneWidget);

    // The Mac slept: the clock moved on, but no timer fired.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    clock.set(DateTime(2026, 11, 26, 13, 20, 40));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(inEntries(find.text('2 h 20 min tracked')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  group('warnings', () {
    Color? colorOf(WidgetTester tester, Finder text) =>
        tester.widget<Text>(text).style?.color;

    testWidgets('an overlap shows its minutes and the project, in red', (
      tester,
    ) async {
      final api = logbook.createProject('api');
      final first = track(
        DateTime(2026, 11, 26, 9),
        DateTime(2026, 11, 26, 10),
      );
      final second = track(
        DateTime(2026, 11, 26, 9, 40),
        DateTime(2026, 11, 26, 11),
        project: api,
      );
      await showApp(tester);

      final warning = inEntries(find.text('Overlaps web by 20 min'));
      expect(warning, findsOneWidget);
      expect(colorOf(tester, warning), LogbookColors.light.bad);
      expect(
        find.descendant(
          of: find.byKey(Key('warning-${second.id}')),
          matching: find.text('Overlaps web by 20 min'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(Key('warning-${first.id}')), findsNothing);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a cross-day entry shows its end date and time, in red', (
      tester,
    ) async {
      track(DateTime(2026, 11, 25, 23), DateTime(2026, 11, 26, 1, 15));
      await showApp(tester);

      final warning = inEntries(find.text('Ends on Thu, 26 Nov 2026 at 01:15'));
      expect(warning, findsOneWidget);
      expect(colorOf(tester, warning), LogbookColors.light.bad);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('an entry without a problem shows no warning', (tester) async {
      track(DateTime(2026, 11, 25, 23), DateTime(2026, 11, 26));
      track(DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));
      track(DateTime(2026, 11, 26, 10), DateTime(2026, 11, 26, 11));
      await showApp(tester);

      expect(inEntries(find.textContaining('Overlaps')), findsNothing);
      expect(inEntries(find.textContaining('Ends on')), findsNothing);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('an entry can show both warnings', (tester) async {
      track(DateTime(2026, 11, 25, 20), DateTime(2026, 11, 25, 23));
      track(DateTime(2026, 11, 25, 22), DateTime(2026, 11, 26, 1));
      await showApp(tester);

      expect(
        inEntries(find.text('Overlaps web by 1 h 00 min')),
        findsOneWidget,
      );
      expect(
        inEntries(find.text('Ends on Thu, 26 Nov 2026 at 01:00')),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox());
    });
  });
}
