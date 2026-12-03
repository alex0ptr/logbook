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

  /// Types [text] into the field with [key] and confirms with Enter.
  Future<void> enter(WidgetTester tester, Key key, String text) async {
    await tester.enterText(find.byKey(key), text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  /// What the field with [key] shows.
  String shown(WidgetTester tester, Key key) => tester
      .widget<TextField>(
        find.descendant(of: find.byKey(key), matching: find.byType(TextField)),
      )
      .controller!
      .text;

  testWidgets('start, duration and end are edited with the core semantics', (
    tester,
  ) async {
    final entry = track(DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));
    await showApp(tester);
    final id = entry.id;
    expect(shown(tester, Key('start-$id')), '09:00');
    expect(shown(tester, Key('duration-$id')), '1:00');
    expect(shown(tester, Key('end-$id')), '10:00');

    await enter(tester, Key('start-$id'), '10:30');
    expect(logbook.listEntries().single.start, DateTime(2026, 11, 26, 10, 30));
    expect(logbook.listEntries().single.end, DateTime(2026, 11, 26, 11, 30));
    expect(shown(tester, Key('end-$id')), '11:30');

    await enter(tester, Key('duration-$id'), '0:45');
    expect(logbook.listEntries().single.end, DateTime(2026, 11, 26, 11, 15));
    expect(shown(tester, Key('duration-$id')), '0:45');

    await enter(tester, Key('end-$id'), '12:00');
    expect(logbook.listEntries().single.start, DateTime(2026, 11, 26, 10, 30));
    expect(logbook.listEntries().single.end, DateTime(2026, 11, 26, 12));
    expect(shown(tester, Key('duration-$id')), '1:30');

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an invalid edit reverts the field and shows the error', (
    tester,
  ) async {
    final entry = track(DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));
    await showApp(tester);
    final id = entry.id;

    await enter(tester, Key('end-$id'), '09:00');
    expect(find.text('The end must be after the start.'), findsOneWidget);
    expect(shown(tester, Key('end-$id')), '10:00');

    await enter(tester, Key('duration-$id'), '0:00');
    expect(
      find.text('A duration must be at least one minute.'),
      findsOneWidget,
    );
    expect(shown(tester, Key('duration-$id')), '1:00');

    await enter(tester, Key('start-$id'), 'soon');
    expect(find.text('Enter a time as hh:mm, e.g. 09:30.'), findsOneWidget);
    expect(shown(tester, Key('start-$id')), '09:00');

    expect(logbook.listEntries(), [entry]);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an end on a later day shows how many days later', (
    tester,
  ) async {
    final overnight = track(
      DateTime(2026, 11, 25, 23),
      DateTime(2026, 11, 26, 1, 30),
    );
    track(DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));
    await showApp(tester);

    expect(find.text('+1d'), findsOneWidget);
    expect(shown(tester, Key('end-${overnight.id}')), '01:30');

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('play on an entry with a note starts the entry with that note', (
    tester,
  ) async {
    final entry = track(DateTime(2026, 11, 26, 8), DateTime(2026, 11, 26, 9));
    logbook.updateEntry(entry.id, note: 'fix login');
    await showApp(tester);

    await tester.tap(find.byKey(Key('play-${entry.id}')));
    await tester.pumpAndSettle();

    expect(logbook.status()!.entry.note, 'fix login');

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('play on an entry of the running project takes its note', (
    tester,
  ) async {
    final entry = track(DateTime(2026, 11, 26, 8), DateTime(2026, 11, 26, 9));
    logbook.updateEntry(entry.id, note: 'fix login');
    final running = logbook.start(web.id);
    await showApp(tester);

    await tester.tap(find.byKey(Key('play-${entry.id}')));
    await tester.pumpAndSettle();

    expect(logbook.status()!.entry.id, running.id);
    expect(logbook.status()!.entry.note, 'fix login');
    expect(shown(tester, Key('player-note-${running.id}')), 'fix login');

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the player shows the note of the running entry', (tester) async {
    await showApp(tester);
    final player = find.byKey(const Key('player'));
    expect(
      find.descendant(of: player, matching: find.text('fix login')),
      findsNothing,
    );

    logbook.start(web.id, note: 'fix login');
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: player, matching: find.text('fix login')),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the note of the running entry is edited in the player', (
    tester,
  ) async {
    final running = logbook.start(web.id);
    await showApp(tester);
    final field = Key('player-note-${running.id}');
    expect(shown(tester, field), '');

    await enter(tester, field, ' fix login ');

    expect(logbook.status()!.entry.note, 'fix login');
    expect(shown(tester, field), 'fix login');

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the project of an entry is picked in a searchable dialog', (
    tester,
  ) async {
    final api = logbook.createProject('acme/api');
    logbook.createProject('acme/docs');
    final entry = track(DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));
    await showApp(tester);

    await tester.tap(find.byKey(Key('menu-${entry.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change project…'));
    await tester.pumpAndSettle();

    Finder inDialog(String text) =>
        find.descendant(of: find.byType(Dialog), matching: find.text(text));
    expect(inDialog('web'), findsOneWidget);
    expect(inDialog('acme/api'), findsOneWidget);
    expect(inDialog('acme/docs'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('project-search')), 'AP');
    await tester.pumpAndSettle();
    expect(inDialog('acme/api'), findsOneWidget);
    expect(inDialog('acme/docs'), findsNothing);
    expect(inDialog('web'), findsNothing);

    await tester.tap(inDialog('acme/api'));
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsNothing);
    expect(logbook.listEntries().single.projectId, api.id);
    expect(
      find.descendant(
        of: find.byKey(const Key('entries')),
        matching: find.text('acme/api'),
      ),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Enter in the project search picks the first match', (
    tester,
  ) async {
    logbook.createProject('acme/api');
    final docs = logbook.createProject('acme/docs');
    final entry = track(DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));
    await showApp(tester);

    await tester.tap(find.byKey(Key('menu-${entry.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change project…'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('project-search')), 'doc');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(logbook.listEntries().single.projectId, docs.id);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a search without a match says so and picks nothing', (
    tester,
  ) async {
    final entry = track(DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));
    await showApp(tester);

    await tester.tap(find.byKey(Key('menu-${entry.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change project…'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('project-search')), 'zzz');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.text('No project matches.'), findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);
    expect(logbook.listEntries().single.projectId, web.id);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('deleting an entry removes it', (tester) async {
    final keep = track(DateTime(2026, 11, 26, 8), DateTime(2026, 11, 26, 9));
    final gone = track(DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));
    await showApp(tester);

    await tester.tap(find.byKey(Key('menu-${gone.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(logbook.listEntries(), [keep]);
    expect(find.byKey(Key('end-${gone.id}')), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('play on an entry starts its project and ends the running one', (
    tester,
  ) async {
    final api = logbook.createProject('api');
    final entry = track(DateTime(2026, 11, 26, 8), DateTime(2026, 11, 26, 9));
    clock.set(DateTime(2026, 11, 26, 17));
    logbook.start(api.id);
    clock.set(DateTime(2026, 11, 26, 18));
    await showApp(tester);

    await tester.tap(find.byKey(Key('play-${entry.id}')));
    await tester.pumpAndSettle();

    expect(logbook.status()!.project, web);
    expect(logbook.listEntries().map((e) => e.projectId), [web.id, api.id]);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('changing the day moves the entry there and jumps to it', (
    tester,
  ) async {
    // A long timeline, so that jumping is visible.
    for (var day = 1; day <= 26; day++) {
      track(DateTime(2026, 11, day, 9), DateTime(2026, 11, day, 10));
    }
    final moved = logbook.listEntries().last;
    await showApp(tester);
    expect(find.byKey(Key('menu-${moved.id}')), findsOneWidget);

    // September 1st is beyond the 60 days that are loaded at first.
    await tester.tap(find.byKey(Key('menu-${moved.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change day…'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).last, '09/01/2026');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final entry = logbook.listEntries().first;
    expect(entry.id, moved.id);
    expect(entry.start, DateTime(2026, 9, 1, 9));
    expect(entry.end, DateTime(2026, 9, 1, 10));
    final header = find.descendant(
      of: find.byKey(const Key('entries')),
      matching: find.text('Tue, 1 Sep 2026'),
    );
    expect(header, findsOneWidget);
    final viewport = tester.getRect(find.byKey(const Key('entries')));
    expect(viewport.contains(tester.getCenter(header)), isTrue);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the note is edited in place and saved at once', (tester) async {
    final entry = track(DateTime(2026, 11, 26, 9), DateTime(2026, 11, 26, 10));
    await showApp(tester);

    await enter(tester, Key('note-${entry.id}'), '  fix login ');

    expect(logbook.listEntries().single.note, 'fix login');
    expect(shown(tester, Key('note-${entry.id}')), 'fix login');

    await tester.pumpWidget(const SizedBox());
  });
}
