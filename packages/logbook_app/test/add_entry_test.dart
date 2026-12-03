import 'package:flutter_test/flutter_test.dart';
import 'package:logbook_app/src/app.dart';
import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late FakeClock clock;
  late Logbook logbook;
  late Project web;
  late Project api;

  setUp(() {
    clock = FakeClock(DateTime(2026, 11, 26, 18));
    logbook = Logbook(store: InMemoryStore(), clock: clock);
    web = logbook.createProject('web');
    api = logbook.createProject('acme/api');
  });

  tearDown(() => logbook.dispose());

  Future<void> showApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(LogbookApp(logbook: logbook));
    await tester.pumpAndSettle();
  }

  /// Opens the project search from the plus of the day and picks the first
  /// project matching [search].
  Future<void> addEntry(WidgetTester tester, String day, String search) async {
    await tester.tap(find.byKey(Key('add-entry-$day')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('project-search')), search);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  testWidgets('an entry added to a day starts where its last entry ends', (
    tester,
  ) async {
    logbook.createEntry(
      web.id,
      start: DateTime(2026, 11, 26, 9),
      end: DateTime(2026, 11, 26, 11, 15),
    );
    await showApp(tester);

    await addEntry(tester, '2026-11-26', 'api');

    final added = logbook.listEntries().last;
    expect(added.projectId, api.id);
    expect(added.start, DateTime(2026, 11, 26, 11, 15));
    expect(added.end, DateTime(2026, 11, 26, 11, 45));

    // Its start is ready to be typed over.
    final start = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(Key('start-${added.id}')),
        matching: find.byType(TextField),
      ),
    );
    expect(start.focusNode!.hasFocus, isTrue);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the plus sits under the last entry of the day and tells '
      'where the entry starts', (tester) async {
    final last = logbook.createEntry(
      web.id,
      start: DateTime(2026, 11, 26, 9),
      end: DateTime(2026, 11, 26, 11, 15),
    );
    await showApp(tester);

    final plus = find.byKey(const Key('add-entry-2026-11-26'));
    expect(
      find.descendant(of: plus, matching: find.text('Add entry from 11:15')),
      findsOneWidget,
    );
    expect(
      tester.getRect(plus).top,
      greaterThanOrEqualTo(
        tester.getRect(find.byKey(ValueKey(last.id))).bottom,
      ),
    );

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an entry added to an empty day starts at nine', (tester) async {
    await showApp(tester);

    await addEntry(tester, '2026-11-26', 'web');

    final added = logbook.listEntries().single;
    expect(added.projectId, web.id);
    expect(added.start, DateTime(2026, 11, 26, 9));
    expect(added.duration, const Duration(minutes: 30));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('dismissing the project search adds nothing', (tester) async {
    await showApp(tester);

    await tester.tap(find.byKey(const Key('add-entry-2026-11-26')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsNothing);
    expect(logbook.listEntries(), isEmpty);

    await tester.pumpWidget(const SizedBox());
  });
}
