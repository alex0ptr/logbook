import 'package:flutter_test/flutter_test.dart';
import 'package:logbook_app/src/app.dart';
import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late FakeClock clock;
  late Logbook logbook;
  late Project api;
  late Project web;

  setUp(() {
    clock = FakeClock(DateTime(2026, 11, 26, 13, 58));
    logbook = Logbook(store: InMemoryStore(), clock: clock);
    api = logbook.createProject('acme/api');
    web = logbook.createProject('acme/web');
  });

  tearDown(() => logbook.dispose());

  Future<void> showApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(LogbookApp(logbook: logbook));
  }

  /// Tracks api from 13:00 to 13:58, then web from [webStart] on; the clock
  /// stands at 14:35.
  void trackThenRun(DateTime webStart) {
    clock.set(DateTime(2026, 11, 26, 13));
    logbook.start(api.id);
    clock.set(DateTime(2026, 11, 26, 13, 58));
    logbook.stop();
    clock.set(webStart);
    logbook.start(web.id);
    clock.set(DateTime(2026, 11, 26, 14, 35));
  }

  Finder inPlayer(Finder finder) =>
      find.descendant(of: find.byKey(const Key('player')), matching: finder);

  group('the start of the running entry', () {
    testWidgets('is shown under the elapsed time and can be typed over', (
      tester,
    ) async {
      trackThenRun(DateTime(2026, 11, 26, 14, 12));
      await showApp(tester);
      final running = logbook.status()!.entry;
      final field = inPlayer(find.byKey(Key('player-start-${running.id}')));

      expect(inPlayer(find.text('since')), findsOneWidget);
      expect(
        find.descendant(of: field, matching: find.text('14:12')),
        findsOneWidget,
      );

      await tester.enterText(
        find.descendant(of: field, matching: find.byType(TextField)),
        '14:05',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(logbook.status()!.entry.start, DateTime(2026, 11, 26, 14, 5));
      expect(inPlayer(find.text('0:30')), findsOneWidget);
    });

    testWidgets('falls back quietly when the new start is refused', (
      tester,
    ) async {
      trackThenRun(DateTime(2026, 11, 26, 14, 12));
      await showApp(tester);
      final running = logbook.status()!.entry;
      final input = find.descendant(
        of: inPlayer(find.byKey(Key('player-start-${running.id}'))),
        matching: find.byType(TextField),
      );

      for (final text in ['15:00', 'soon']) {
        await tester.enterText(input, text);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();

        expect(logbook.status()!.entry.start, DateTime(2026, 11, 26, 14, 12));
        expect(find.byType(SnackBar), findsNothing);
        expect(tester.widget<TextField>(input).controller!.text, '14:12');
      }
    });
  });

  group('the close-break button', () {
    testWidgets('moves the start to the end of the entry before the break', (
      tester,
    ) async {
      trackThenRun(DateTime(2026, 11, 26, 14, 12));
      await showApp(tester);
      final button = inPlayer(find.byKey(const Key('player-close-break')));

      expect(button, findsOneWidget);
      expect(
        find.byTooltip('Start at 13:58, closing the 14 min break'),
        findsOneWidget,
      );

      await tester.tap(button);
      await tester.pump();

      final status = logbook.status()!;
      expect(status.project.id, web.id);
      expect(status.entry.start, DateTime(2026, 11, 26, 13, 58));
      expect(inPlayer(find.text('0:37')), findsOneWidget);
      expect(button, findsNothing);
    });

    testWidgets('is not there without a break before the running entry', (
      tester,
    ) async {
      trackThenRun(DateTime(2026, 11, 26, 13, 59));
      await showApp(tester);

      expect(find.byKey(const Key('player-close-break')), findsNothing);
    });
  });
}
