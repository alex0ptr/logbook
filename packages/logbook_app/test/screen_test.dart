import 'package:flutter/services.dart';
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
    clock = FakeClock(DateTime(2026, 11, 26, 9));
    logbook = Logbook(store: InMemoryStore(), clock: clock);
  });

  tearDown(() => logbook.dispose());

  Future<void> showApp(WidgetTester tester, {bool settle = true}) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(LogbookApp(logbook: logbook));
    if (settle) await tester.pumpAndSettle();
  }

  /// Lets the double-tap timer of the divider run out before the test ends.
  Future<void> end(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpWidget(const SizedBox());
  }

  group('split view', () {
    final divider = find.byKey(const Key('split-divider'));
    double sideWidth(WidgetTester tester) =>
        tester.getSize(find.byKey(const Key('split-start'))).width;

    testWidgets('starts at 320 px and follows a drag', (tester) async {
      await showApp(tester);
      expect(sideWidth(tester), 320);

      await tester.drag(divider, const Offset(100, 0));
      await tester.pump();

      expect(sideWidth(tester), 420);

      await end(tester);
    });

    testWidgets('keeps at least 240 px and at most 60 % of the width', (
      tester,
    ) async {
      await showApp(tester);

      await tester.drag(divider, const Offset(-500, 0));
      await tester.pump();
      expect(sideWidth(tester), 240);

      await tester.drag(divider, const Offset(2000, 0));
      await tester.pump();
      expect(sideWidth(tester), 720);

      await end(tester);
    });

    testWidgets('a double click resets it', (tester) async {
      await showApp(tester);
      await tester.drag(divider, const Offset(150, 0));
      await tester.pump();
      expect(sideWidth(tester), 470);

      await tester.tap(divider);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(divider);
      await tester.pumpAndSettle();

      expect(sideWidth(tester), 320);

      await end(tester);
    });

    testWidgets('the arrow keys adjust it once the divider has focus', (
      tester,
    ) async {
      await showApp(tester);
      await tester.tap(divider);
      await tester.pump(const Duration(milliseconds: 400));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(sideWidth(tester), 352);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(sideWidth(tester), 336);

      await end(tester);
    });
  });

  group('theme', () {
    Brightness shown(WidgetTester tester) =>
        Theme.of(tester.element(find.byType(Scaffold).first)).brightness;

    testWidgets('follows the system by default', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await showApp(tester);

      expect(shown(tester), Brightness.dark);

      await end(tester);
    });

    testWidgets('the toggle switches to the other theme and back', (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await showApp(tester);
      expect(shown(tester), Brightness.light);

      await tester.tap(find.byTooltip('Switch to dark mode'));
      await tester.pumpAndSettle();
      expect(shown(tester), Brightness.dark);
      expect(
        Theme.of(tester.element(find.byType(Scaffold).first))
            .scaffoldBackgroundColor,
        LogbookColors.dark.background,
      );

      await tester.tap(find.byTooltip('Switch to light mode'));
      await tester.pumpAndSettle();
      expect(shown(tester), Brightness.light);

      await end(tester);
    });
  });

  group('player', () {
    double pulse(WidgetTester tester) => tester
        .widget<FadeTransition>(find.byKey(const Key('player-pulse')))
        .opacity
        .value;

    testWidgets('shows project, description and elapsed time', (tester) async {
      final web = logbook.createProject('web', description: 'Relaunch');
      logbook.start(web.id);
      await showApp(tester);

      final player = find.byKey(const Key('player'));
      for (final text in ['web', 'Relaunch', '0:00']) {
        expect(
          find.descendant(of: player, matching: find.text(text)),
          findsOneWidget,
        );
      }

      await end(tester);
    });

    testWidgets('a calm pulse in the project color moves while tracking', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures();
      final web = logbook.createProject('web');
      logbook.start(web.id);
      await showApp(tester, settle: false);
      await tester.pump();

      final first = pulse(tester);
      await tester.pump(const Duration(milliseconds: 1200));
      final later = pulse(tester);

      expect(later, isNot(first));
      for (final value in [first, later]) {
        expect(value, inInclusiveRange(0.4, 1));
      }
      final dot = tester.widget<CircleAvatar>(
        find.byKey(const Key('player-color')),
      );
      expect(dot.backgroundColor, Color(web.color));

      await end(tester);
    });

    testWidgets('the pulse stands still with reduced motion', (tester) async {
      final web = logbook.createProject('web');
      logbook.start(web.id);
      await showApp(tester);

      final first = pulse(tester);
      await tester.pump(const Duration(milliseconds: 1200));

      expect(pulse(tester), first);

      await end(tester);
    });
  });
}
