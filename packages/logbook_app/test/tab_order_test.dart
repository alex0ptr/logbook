import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logbook_app/src/app.dart';
import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Logbook logbook;

  setUp(() {
    logbook = Logbook(
      store: InMemoryStore(),
      clock: FakeClock(DateTime(2026, 11, 26, 9)),
    );
  });

  tearDown(() => logbook.dispose());

  Future<void> showApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(LogbookApp(logbook: logbook));
    await tester.pumpAndSettle();
  }

  Future<void> tab(WidgetTester tester, {bool backwards = false}) async {
    if (backwards) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    if (backwards) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
  }

  /// What has the cursor: `name`, `description` or `estimate` for a field of
  /// the new project form, the label of a button, or `other`.
  String focused(WidgetTester tester) {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return 'none';
    final field = context.findAncestorWidgetOfExactType<TextField>();
    final key = field?.key;
    if (key is ValueKey<String> && key.value.startsWith('new-project-')) {
      return key.value.substring('new-project-'.length);
    }
    // The exact type is needed to find an ancestor, so each kind of button
    // the form has is tried.
    final child =
        context.findAncestorWidgetOfExactType<TextButton>()?.child ??
        context.findAncestorWidgetOfExactType<FilledButton>()?.child;
    if (child case Text(:final data?)) return data;
    return 'other';
  }

  testWidgets('Tab goes from field to field in the new project form', (
    tester,
  ) async {
    await showApp(tester);
    await tester.tap(find.text('New project'));
    await tester.pumpAndSettle();
    expect(focused(tester), 'name');

    await tab(tester);
    expect(focused(tester), 'description');

    await tab(tester);
    expect(focused(tester), 'estimate');

    await tab(tester);
    expect(focused(tester), 'Cancel');

    await tab(tester);
    expect(focused(tester), 'Create');

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Shift-Tab goes back', (tester) async {
    await showApp(tester);
    await tester.tap(find.text('New project'));
    await tester.pumpAndSettle();
    await tab(tester);
    await tab(tester);
    expect(focused(tester), 'estimate');

    await tab(tester, backwards: true);
    expect(focused(tester), 'description');

    await tab(tester, backwards: true);
    expect(focused(tester), 'name');

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a project can be created from the keyboard alone', (
    tester,
  ) async {
    await showApp(tester);
    await tester.tap(find.text('New project'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('new-project-name')),
      'acme/web',
    );
    await tab(tester);
    await tester.enterText(
      find.byKey(const Key('new-project-description')),
      'Relaunch',
    );
    await tab(tester);
    await tester.enterText(
      find.byKey(const Key('new-project-estimate')),
      '8:00',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    final project = logbook.listProjects().single;
    expect(project.name, 'acme/web');
    expect(project.description, 'Relaunch');
    expect(project.estimate, const Duration(hours: 8));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Tab goes from field to field when editing a project in place', (
    tester,
  ) async {
    final web = logbook.createProject('web');
    await showApp(tester);
    await tester.tap(find.byTooltip('Edit web'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('project-name-${web.id}')));
    await tester.pumpAndSettle();

    await tab(tester);
    await tester.enterText(
      find.byKey(Key('project-description-${web.id}')),
      'Shop',
    );
    await tab(tester);
    await tester.enterText(
      find.byKey(Key('project-estimate-${web.id}')),
      '2:00',
    );
    await tab(tester);

    // Leaving a field saves it, so Tab alone carries the edits through.
    final project = logbook.listProjects().single;
    expect(project.description, 'Shop');
    expect(project.estimate, const Duration(hours: 2));

    await tester.pumpWidget(const SizedBox());
  });
}
