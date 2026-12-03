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
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(LogbookApp(logbook: logbook));
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, Key key, String text) async {
    await tester.enterText(find.byKey(key), text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  String shown(WidgetTester tester, Key key) => tester
      .widget<TextField>(
        find.descendant(of: find.byKey(key), matching: find.byType(TextField)),
      )
      .controller!
      .text;

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  IconButton button(WidgetTester tester, String tooltip) =>
      tester.widget<IconButton>(
        find.ancestor(
          of: find.byTooltip(tooltip),
          matching: find.byType(IconButton),
        ),
      );

  Future<void> end(WidgetTester tester) => tester.pumpWidget(const SizedBox());

  testWidgets('New project opens a form that creates a full project', (
    tester,
  ) async {
    await showApp(tester);
    expect(find.byKey(const Key('new-project-name')), findsNothing);

    await tapText(tester, 'New project');
    await tester.enterText(
      find.byKey(const Key('new-project-description')),
      'Relaunch',
    );
    await tester.enterText(
      find.byKey(const Key('new-project-estimate')),
      '40:30',
    );
    await enter(tester, const Key('new-project-name'), 'acme/web');

    final project = logbook.listProjects().single;
    expect(project.name, 'acme/web');
    expect(project.description, 'Relaunch');
    expect(project.estimate, const Duration(hours: 40, minutes: 30));
    expect(find.byKey(const Key('new-project-name')), findsNothing);
    expect(find.text('Relaunch'), findsOneWidget);

    await end(tester);
  });

  testWidgets('a bad estimate in the form shows an error and keeps it open', (
    tester,
  ) async {
    await showApp(tester);

    await tapText(tester, 'New project');
    await tester.enterText(
      find.byKey(const Key('new-project-estimate')),
      'soon',
    );
    await enter(tester, const Key('new-project-name'), 'web');

    expect(find.text('Enter an estimate as h:mm, e.g. 8:00.'), findsOneWidget);
    expect(logbook.listProjects(), isEmpty);
    expect(find.byKey(const Key('new-project-name')), findsOneWidget);

    await end(tester);
  });

  testWidgets('a project is edited in place, field by field', (tester) async {
    final web = logbook.createProject('acme/web');
    clock.set(DateTime(2026, 11, 26, 9));
    logbook.start(web.id);
    clock.set(DateTime(2026, 11, 26, 10));
    logbook.stop();
    await showApp(tester);

    await tester.tap(find.byTooltip('Edit acme/web'));
    await tester.pumpAndSettle();
    final id = web.id;
    expect(shown(tester, Key('project-name-$id')), 'acme/web');

    await enter(tester, Key('project-name-$id'), 'zeta/site');
    await enter(tester, Key('project-description-$id'), 'Relaunch');
    await enter(tester, Key('project-estimate-$id'), '8:00');

    final project = logbook.listProjects().single;
    expect(project.name, 'zeta/site');
    expect(project.description, 'Relaunch');
    expect(project.estimate, const Duration(hours: 8));
    expect(shown(tester, Key('project-estimate-$id')), '8:00');
    // The time entry stays attached to the renamed project.
    expect(logbook.listEntries().single.projectId, id);
    expect(find.text('zeta/site'), findsWidgets);

    await enter(tester, Key('project-estimate-$id'), '');
    expect(logbook.listProjects().single.estimate, isNull);

    await end(tester);
  });

  testWidgets('an invalid edit shows the error and reverts the field', (
    tester,
  ) async {
    final web = logbook.createProject('web');
    logbook.createProject('api');
    await showApp(tester);

    await tester.tap(find.byTooltip('Edit web'));
    await tester.pumpAndSettle();
    await enter(tester, Key('project-name-${web.id}'), 'API');

    expect(find.text('A project named "API" already exists.'), findsOneWidget);
    expect(shown(tester, Key('project-name-${web.id}')), 'web');
    expect(logbook.listProjects().first.name, 'web');

    await enter(tester, Key('project-estimate-${web.id}'), 'x');
    expect(shown(tester, Key('project-estimate-${web.id}')), '');

    await end(tester);
  });

  testWidgets('archived projects are hidden until shown and can be restored', (
    tester,
  ) async {
    logbook.createProject('web');
    logbook.createProject('api');
    await showApp(tester);

    await tester.tap(find.byTooltip('Archive api'));
    await tester.pumpAndSettle();
    expect(logbook.listProjects().map((p) => p.name), ['web']);
    expect(find.byTooltip('Start api'), findsNothing);

    await tester.tap(find.byTooltip('Show archived projects'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Restore api'), findsOneWidget);
    final play = button(tester, 'Start api');
    expect(play.onPressed, isNull);

    await tester.tap(find.byTooltip('Restore api'));
    await tester.pumpAndSettle();
    expect(logbook.listProjects().map((p) => p.name), ['web', 'api']);
    expect(find.byTooltip('Archive api'), findsOneWidget);

    await end(tester);
  });

  testWidgets('the running project cannot be archived', (tester) async {
    final web = logbook.createProject('web');
    logbook.start(web.id);
    await showApp(tester);

    final archive = button(tester, 'Archive web');

    expect(archive.onPressed, isNull);

    await end(tester);
  });

  testWidgets('projects are never deletable', (tester) async {
    logbook.createProject('web');
    await showApp(tester);

    expect(find.byTooltip('Delete web'), findsNothing);
    expect(find.byIcon(Icons.delete_rounded), findsNothing);

    await end(tester);
  });

  testWidgets('searching filters by name and description as you type', (
    tester,
  ) async {
    logbook.createProject('acme/web', description: 'Relaunch of the shop');
    logbook.createProject('internal/meeting');
    await showApp(tester);

    await tester.enterText(find.byKey(const Key('projects-search')), 'shop');
    await tester.pumpAndSettle();
    expect(find.byTooltip('Start acme/web'), findsOneWidget);
    expect(find.byTooltip('Start internal/meeting'), findsNothing);

    await tester.enterText(find.byKey(const Key('projects-search')), 'MEET');
    await tester.pumpAndSettle();
    expect(find.byTooltip('Start acme/web'), findsNothing);
    expect(find.byTooltip('Start internal/meeting'), findsOneWidget);

    await end(tester);
  });

  testWidgets('an entry shows its project description and no play for an '
      'archived project', (tester) async {
    final web = logbook.createProject('web', description: 'Relaunch');
    final api = logbook.createProject('api');
    clock.set(DateTime(2026, 11, 26, 9));
    logbook.start(web.id);
    clock.set(DateTime(2026, 11, 26, 10));
    logbook.start(api.id);
    clock.set(DateTime(2026, 11, 26, 11));
    final apiEntry = logbook.stop()!;
    clock.set(DateTime(2026, 11, 26, 18));
    logbook.archiveProject(api.id);
    await showApp(tester);

    final entries = find.byKey(const Key('entries'));
    expect(
      find.descendant(
        of: entries,
        matching: find.textContaining('Relaunch', findRichText: true),
      ),
      findsOneWidget,
    );
    final play = tester.widget<IconButton>(
      find.byKey(Key('play-${apiEntry.id}')),
    );
    expect(play.onPressed, isNull);

    await end(tester);
  });
}
