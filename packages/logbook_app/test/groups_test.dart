import 'package:flutter_test/flutter_test.dart';
import 'package:logbook_app/src/app.dart';
import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late FakeClock clock;
  late Logbook logbook;

  setUp(() {
    clock = FakeClock(DateTime(2026, 11, 26, 18));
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

  List<String> order() => [
    for (final block in logbook.projectBlocks())
      switch (block) {
        ProjectGroup(:final name) => name,
        UngroupedProject(:final project) => project.name,
      },
  ];

  testWidgets('a group shows its name, count and the rest of the names', (
    tester,
  ) async {
    logbook.createProject('acme/web/api');
    logbook.createProject('acme/docs');
    logbook.createProject('solo');
    await showApp(tester);

    expect(find.text('acme'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('web/api'), findsOneWidget);
    expect(find.text('docs'), findsOneWidget);
    expect(find.text('acme/docs'), findsNothing);
    expect(find.text('solo'), findsOneWidget);
    // The rows are alphabetical: docs before web/api.
    expect(
      tester.getTopLeft(find.text('docs')).dy,
      lessThan(tester.getTopLeft(find.text('web/api')).dy),
    );

    await end(tester);
  });

  testWidgets('a group collapses and expands', (tester) async {
    logbook.createProject('acme/web');
    await showApp(tester);
    expect(find.byTooltip('Start acme/web'), findsOneWidget);

    await tester.tap(find.byTooltip('Collapse acme'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Start acme/web'), findsNothing);
    expect(find.text('acme'), findsOneWidget);

    await tester.tap(find.byTooltip('Expand acme'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Start acme/web'), findsOneWidget);

    await end(tester);
  });

  testWidgets('the group color is changed with a color picker', (tester) async {
    logbook.createProject('acme/web');
    await showApp(tester);

    await tester.tap(find.byTooltip('Change color of acme'));
    await tester.pumpAndSettle();
    final swatch = projectPalette.last;
    await tester.tap(find.byKey(Key('swatch-$swatch')));
    await tester.pumpAndSettle();

    expect((logbook.projectBlocks().single as ProjectGroup).color, swatch);
    expect(find.byKey(Key('swatch-$swatch')), findsNothing);

    await end(tester);
  });

  testWidgets('blocks are reordered by dragging their handle', (tester) async {
    logbook.createProject('acme/web');
    logbook.createProject('solo');
    logbook.createProject('zeta/site');
    await showApp(tester);
    expect(order(), ['acme', 'solo', 'zeta']);

    await tester.timedDrag(
      find.byKey(const Key('drag-group:zeta')),
      const Offset(0, -300),
      const Duration(milliseconds: 600),
    );
    await tester.pumpAndSettle();

    expect(order().first, 'zeta');
    expect(order().length, 3);

    await end(tester);
  });

  testWidgets('a block dragged down lands behind the ones it passes', (
    tester,
  ) async {
    logbook.createProject('acme/web');
    logbook.createProject('solo');
    logbook.createProject('zeta/site');
    await showApp(tester);

    await tester.timedDrag(
      find.byKey(const Key('drag-group:acme')),
      const Offset(0, 300),
      const Duration(milliseconds: 600),
    );
    await tester.pumpAndSettle();

    expect(order(), ['solo', 'zeta', 'acme']);

    await end(tester);
  });

  testWidgets('a project plays in its color, an entry shows its group rail', (
    tester,
  ) async {
    final web = logbook.createProject('acme/web');
    logbook.setProjectColor(web.id, 0xFF112233);
    logbook.setGroupColor('acme', 0xFF445566);
    clock.set(DateTime(2026, 11, 26, 9));
    logbook.start(web.id);
    clock.set(DateTime(2026, 11, 26, 10));
    final entry = logbook.stop()!;
    clock.set(DateTime(2026, 11, 26, 18));
    await showApp(tester);

    final play = tester.widget<IconButton>(
      find.ancestor(
        of: find.byTooltip('Start acme/web').first,
        matching: find.byType(IconButton),
      ),
    );
    // At rest the icon has the project's color on a round tint of it; the
    // circle fills with the color under the pointer.
    expect(play.style!.foregroundColor!.resolve({}), const Color(0xFF112233));
    expect(
      play.style!.backgroundColor!.resolve({}),
      const Color(0xFF112233).withValues(alpha: 0.17),
    );
    expect(
      play.style!.backgroundColor!.resolve({WidgetState.hovered}),
      const Color(0xFF112233),
    );
    final rail = tester.widget<ColoredBox>(find.byKey(Key('rail-${entry.id}')));
    expect(rail.color, const Color(0xFF445566));

    await end(tester);
  });
}
