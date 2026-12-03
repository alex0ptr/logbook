import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logbook_app/src/app.dart';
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

  TimeEntry book(DateTime start, {List<String>? externalIds}) =>
      logbook.createEntry(
        web.id,
        start: start,
        duration: const Duration(hours: 1),
        externalIds: externalIds,
      );

  Future<void> showApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(LogbookApp(logbook: logbook));
    await tester.pumpAndSettle();
  }

  testWidgets('an entry without external IDs shows no info bubble', (
    tester,
  ) async {
    final entry = book(DateTime(2026, 11, 26, 9));
    await showApp(tester);

    expect(find.byKey(Key('external-ids-${entry.id}')), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an entry with external IDs shows a bubble, one ID per line', (
    tester,
  ) async {
    final plain = book(DateTime(2026, 11, 26, 8));
    final entry = book(
      DateTime(2026, 11, 26, 9),
      externalIds: ['urn:cal:event/42', 'urn:cal:event/7'],
    );
    await showApp(tester);

    expect(find.byKey(Key('external-ids-${plain.id}')), findsNothing);
    final bubble = find.byKey(Key('external-ids-${entry.id}'));
    expect(bubble, findsOneWidget);
    expect(
      tester.widget<Tooltip>(bubble).message,
      'urn:cal:event/42\nurn:cal:event/7',
    );

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('hovering the bubble shows the IDs', (tester) async {
    final entry = book(DateTime(2026, 11, 26, 9), externalIds: ['urn:cal:1']);
    await showApp(tester);
    expect(find.text('urn:cal:1'), findsNothing);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(
      tester.getCenter(find.byKey(Key('external-ids-${entry.id}'))),
    );
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('urn:cal:1'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the bubble follows the entry when its IDs change', (
    tester,
  ) async {
    final entry = book(DateTime(2026, 11, 26, 9));
    await showApp(tester);

    logbook.updateEntry(entry.id, externalIds: ['a']);
    await tester.pumpAndSettle();
    expect(find.byKey(Key('external-ids-${entry.id}')), findsOneWidget);

    logbook.updateEntry(entry.id, externalIds: const []);
    await tester.pumpAndSettle();
    expect(find.byKey(Key('external-ids-${entry.id}')), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });
}
