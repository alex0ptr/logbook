import 'package:flutter_test/flutter_test.dart';
import 'package:logbook_app/src/app.dart';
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
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(LogbookApp(logbook: logbook));
  }

  testWidgets('create a project, start it, see it tick and stop it', (
    tester,
  ) async {
    await showApp(tester);
    expect(find.text('Nothing is running'), findsOneWidget);

    await tester.tap(find.text('New project'));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('new-project-name')), 'web');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(logbook.listProjects().map((p) => p.name), ['web']);

    await tester.tap(find.byTooltip('Start web'));
    await tester.pump();
    final player = find.byKey(const Key('player'));
    expect(
      find.descendant(of: player, matching: find.text('web')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: player, matching: find.text('0:00')),
      findsOneWidget,
    );

    // The next full minute is 50 seconds after the start at 9:00:10.
    clock.advance(const Duration(hours: 1, minutes: 7));
    await tester.pump(const Duration(seconds: 50));
    expect(
      find.descendant(of: player, matching: find.text('1:07')),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Stop'));
    await tester.pump();
    expect(find.text('Nothing is running'), findsOneWidget);
    expect(logbook.status(), isNull);
    final entries = find.byKey(const Key('entries'));
    for (final text in ['09:00', '10:07', '1:07']) {
      expect(
        find.descendant(of: entries, matching: find.text(text)),
        findsOneWidget,
      );
    }

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an invalid name shows the domain error', (tester) async {
    await showApp(tester);

    await tester.tap(find.text('New project'));
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('new-project-name')),
      'acme web',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    expect(
      find.text('A project name must not contain whitespace.'),
      findsOneWidget,
    );
    expect(logbook.listProjects(), isEmpty);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('changes made elsewhere appear on screen', (tester) async {
    await showApp(tester);

    final api = logbook.createProject('api');
    logbook.start(api.id);
    await tester.pump();

    expect(find.byTooltip('Start api'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('player')),
        matching: find.text('api'),
      ),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox());
  });
}
