import 'package:flutter_test/flutter_test.dart';
import 'package:logbook_app/src/app.dart';
import 'package:logbook_app/src/theme.dart';
import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late FakeClock clock;
  late Logbook logbook;

  setUp(() {
    clock = FakeClock(DateTime(2026, 11, 26, 9, 0, 10));
    logbook = Logbook(store: InMemoryStore(), clock: clock);
  });

  tearDown(() => logbook.dispose());

  Future<void> showApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(LogbookApp(logbook: logbook));
    await tester.pumpAndSettle();
  }

  Future<void> end(WidgetTester tester) => tester.pumpWidget(const SizedBox());

  void track(Project project, DateTime start, DateTime end) {
    final now = clock.now();
    clock.set(start);
    logbook.start(project.id);
    clock.set(end);
    logbook.stop();
    clock.set(now);
  }

  testWidgets('a project with an estimate shows used of estimate and percent', (
    tester,
  ) async {
    final web = logbook.createProject(
      'web',
      estimate: const Duration(hours: 4),
    );
    logbook.createProject('plain');
    track(web, DateTime(2026, 11, 25, 9), DateTime(2026, 11, 25, 10, 30));
    await showApp(tester);

    expect(find.text('1:30 of 4:00 · 38 %'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byKey(Key('usage-bar-${web.id}')),
    );
    expect(bar.value, closeTo(0.375, 0.001));
    // A project without an estimate has no bar.
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    await end(tester);
  });

  testWidgets('an overrun is marked in red and the bar is full', (
    tester,
  ) async {
    final web = logbook.createProject(
      'web',
      estimate: const Duration(hours: 1),
    );
    track(web, DateTime(2026, 11, 25, 9), DateTime(2026, 11, 25, 11));
    await showApp(tester);

    expect(find.text('2:00 of 1:00 · 200 %'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byKey(Key('usage-bar-${web.id}')),
    );
    expect(bar.value, 1);
    expect(bar.color, LogbookColors.light.bad);
    final text = tester.widget<Text>(find.text('2:00 of 1:00 · 200 %'));
    expect(text.style!.color, LogbookColors.light.bad);
    expect(find.byKey(Key('usage-overrun-${web.id}')), findsOneWidget);

    await end(tester);
  });

  testWidgets('the used time ticks with the running entry', (tester) async {
    final web = logbook.createProject(
      'web',
      estimate: const Duration(hours: 4),
    );
    logbook.start(web.id);
    await showApp(tester);
    expect(find.text('0:00 of 4:00 · 0 %'), findsOneWidget);

    // The next full minute is 50 seconds after the start at 9:00:10.
    clock.advance(const Duration(hours: 1, minutes: 7));
    await tester.pump(const Duration(seconds: 50));

    expect(find.text('1:07 of 4:00 · 28 %'), findsOneWidget);

    await end(tester);
  });

  testWidgets('a new estimate shows up at once', (tester) async {
    final web = logbook.createProject('web');
    track(web, DateTime(2026, 11, 25, 9), DateTime(2026, 11, 25, 11));
    await showApp(tester);
    expect(find.textContaining(' of '), findsNothing);

    logbook.updateProject(web.id, estimate: const Duration(hours: 8));
    await tester.pumpAndSettle();

    expect(find.text('2:00 of 8:00 · 25 %'), findsOneWidget);

    await end(tester);
  });
}
