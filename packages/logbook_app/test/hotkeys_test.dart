import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logbook_app/src/app.dart';
import 'package:logbook_app/src/edit_field.dart';
import 'package:logbook_app/src/hotkeys.dart';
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

  Future<void> showApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(LogbookApp(logbook: logbook));
    await tester.pumpAndSettle();
  }

  Future<void> end(WidgetTester tester) => tester.pumpWidget(const SizedBox());

  final search = find.byKey(const Key('projects-search'));

  bool searchHasFocus(WidgetTester tester) =>
      tester.widget<TextField>(search).focusNode!.hasFocus;

  String searchText(WidgetTester tester) =>
      tester.widget<TextField>(search).controller!.text;

  /// Presses ⌘ and [key] together.
  Future<void> command(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(search, text);
    await tester.pumpAndSettle();
  }

  /// Enter in a text field reaches it as the "done" action of the input.
  Future<void> enter(WidgetTester tester) async {
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  for (final (name, key) in [
    ('⌘K', LogicalKeyboardKey.keyK),
    ('⌘F', LogicalKeyboardKey.keyF),
  ]) {
    group(name, () {
      testWidgets('puts the cursor in the search field', (tester) async {
        logbook.createProject('web');
        await showApp(tester);
        expect(searchHasFocus(tester), isFalse);

        await command(tester, key);

        expect(searchHasFocus(tester), isTrue);

        await end(tester);
      });

      testWidgets('works from another field too', (tester) async {
        final web = logbook.createProject('web');
        logbook.start(web.id);
        await showApp(tester);
        await tester.tap(
          find.byKey(Key('player-note-${logbook.status()!.entry.id}')),
        );
        await tester.pumpAndSettle();
        expect(searchHasFocus(tester), isFalse);

        await command(tester, key);

        expect(searchHasFocus(tester), isTrue);

        await end(tester);
      });

      testWidgets('is typed straight into the field', (tester) async {
        logbook.createProject('acme/web');
        logbook.createProject('solo');
        await showApp(tester);

        await command(tester, key);
        await tester.enterText(search, 'sol');
        await tester.pumpAndSettle();

        expect(find.byTooltip('Start solo'), findsOneWidget);
        expect(find.byTooltip('Start acme/web'), findsNothing);

        await end(tester);
      });
    });
  }

  group('Enter in the search field', () {
    testWidgets('starts the top match and clears the search', (tester) async {
      logbook.createProject('acme/web');
      logbook.createProject('acme/api');
      logbook.createProject('solo');
      await showApp(tester);
      await command(tester, LogicalKeyboardKey.keyF);
      await type(tester, 'acme');

      await enter(tester);

      // Projects of a group are alphabetical, so "api" is on top.
      expect(logbook.status()!.project.name, 'acme/api');
      expect(searchText(tester), isEmpty);
      expect(searchHasFocus(tester), isFalse);
      expect(find.byTooltip('Start solo'), findsOneWidget);

      await end(tester);
    });

    testWidgets('starts the top match of the list as it is shown', (
      tester,
    ) async {
      logbook.createProject('solo');
      logbook.createProject('acme/web');
      await showApp(tester);
      await command(tester, LogicalKeyboardKey.keyF);
      await type(tester, 'o');

      await enter(tester);

      // "solo" is the first block of the list, "acme/web" the second.
      expect(logbook.status()!.project.name, 'solo');

      await end(tester);
    });

    testWidgets('skips a collapsed group', (tester) async {
      logbook.createProject('acme/web');
      logbook.createProject('abc');
      await showApp(tester);
      await tester.tap(find.byTooltip('Collapse acme'));
      await tester.pumpAndSettle();
      await command(tester, LogicalKeyboardKey.keyF);
      await type(tester, 'a');

      await enter(tester);

      expect(logbook.status()!.project.name, 'abc');

      await end(tester);
    });

    testWidgets('skips archived projects when they are shown', (tester) async {
      logbook.archiveProject(logbook.createProject('acme/old').id);
      logbook.createProject('acme/web');
      await showApp(tester);
      await tester.tap(find.byTooltip('Show archived projects'));
      await tester.pumpAndSettle();
      await command(tester, LogicalKeyboardKey.keyF);
      await type(tester, 'acme');

      await enter(tester);

      expect(logbook.status()!.project.name, 'acme/web');

      await end(tester);
    });

    testWidgets('does nothing when nothing matches', (tester) async {
      logbook.createProject('web');
      await showApp(tester);
      await command(tester, LogicalKeyboardKey.keyF);
      await type(tester, 'zzz');

      await enter(tester);

      expect(logbook.status(), isNull);
      expect(searchText(tester), 'zzz');

      await end(tester);
    });

    testWidgets('does nothing when only archived projects match', (
      tester,
    ) async {
      logbook.archiveProject(logbook.createProject('old').id);
      await showApp(tester);
      await tester.tap(find.byTooltip('Show archived projects'));
      await tester.pumpAndSettle();
      await command(tester, LogicalKeyboardKey.keyF);
      await type(tester, 'old');

      await enter(tester);

      expect(logbook.status(), isNull);

      await end(tester);
    });

    testWidgets(
      'does nothing for an empty search, so a stray Enter starts nothing',
      (tester) async {
        logbook.createProject('web');
        await showApp(tester);
        await command(tester, LogicalKeyboardKey.keyF);

        await enter(tester);

        expect(logbook.status(), isNull);

        await end(tester);
      },
    );

    testWidgets('on the running project changes nothing', (tester) async {
      final web = logbook.createProject('web');
      final entry = logbook.start(web.id);
      await showApp(tester);
      await command(tester, LogicalKeyboardKey.keyF);
      await type(tester, 'web');

      await enter(tester);

      expect(logbook.status()!.entry.id, entry.id);
      expect(logbook.listEntries(), isEmpty);

      await end(tester);
    });
  });

  group('the marked match', () {
    testWidgets('is marked while searching, so it is clear what Enter starts', (
      tester,
    ) async {
      final api = logbook.createProject('acme/api');
      logbook.createProject('acme/web');
      await showApp(tester);
      expect(find.byKey(Key('selected-match-${api.id}')), findsNothing);

      await command(tester, LogicalKeyboardKey.keyF);
      await type(tester, 'acme');

      expect(find.byKey(Key('selected-match-${api.id}')), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w.key is Key && '${w.key}'.contains('selected-match'),
        ),
        findsOneWidget,
      );

      await type(tester, '');
      expect(find.byKey(Key('selected-match-${api.id}')), findsNothing);

      await end(tester);
    });
  });

  group('Escape in the search field', () {
    testWidgets('clears the search and leaves the field', (tester) async {
      logbook.createProject('acme/web');
      logbook.createProject('solo');
      await showApp(tester);
      await command(tester, LogicalKeyboardKey.keyF);
      await type(tester, 'sol');

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(searchText(tester), isEmpty);
      expect(searchHasFocus(tester), isFalse);
      expect(find.byTooltip('Start acme/web'), findsOneWidget);
      expect(logbook.status(), isNull);

      await end(tester);
    });
  });

  /// Presses [key] while holding [modifier].
  Future<void> withModifier(
    WidgetTester tester,
    LogicalKeyboardKey modifier,
    LogicalKeyboardKey key,
  ) async {
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();
  }

  group('the arrow keys in the search field', () {
    Future<void> searchFor(WidgetTester tester, String text) async {
      await command(tester, LogicalKeyboardKey.keyK);
      await type(tester, text);
    }

    Future<void> arrow(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    testWidgets('move the mark to another match, which Enter then starts', (
      tester,
    ) async {
      logbook.createProject('acme/api');
      final web = logbook.createProject('acme/web');
      await showApp(tester);
      await searchFor(tester, 'acme');

      await arrow(tester, LogicalKeyboardKey.arrowDown);

      expect(find.byKey(Key('selected-match-${web.id}')), findsOneWidget);
      await enter(tester);
      expect(logbook.status()!.project.id, web.id);

      await end(tester);
    });

    testWidgets('go through the list in the order it is shown, across groups', (
      tester,
    ) async {
      logbook.createProject('solo');
      logbook.createProject('acme/web');
      final third = logbook.createProject('zeta/site');
      await showApp(tester);
      await searchFor(tester, 'e');

      // The matches are "acme/web" and "zeta/site" and, with "solo" out, two.
      await arrow(tester, LogicalKeyboardKey.arrowDown);
      await enter(tester);

      expect(logbook.status()!.project.id, third.id);

      await end(tester);
    });

    testWidgets('up goes back, and neither goes past the ends', (tester) async {
      final api = logbook.createProject('acme/api');
      final web = logbook.createProject('acme/web');
      await showApp(tester);
      await searchFor(tester, 'acme');

      await arrow(tester, LogicalKeyboardKey.arrowUp);
      expect(find.byKey(Key('selected-match-${api.id}')), findsOneWidget);

      await arrow(tester, LogicalKeyboardKey.arrowDown);
      await arrow(tester, LogicalKeyboardKey.arrowDown);
      await arrow(tester, LogicalKeyboardKey.arrowDown);
      expect(find.byKey(Key('selected-match-${web.id}')), findsOneWidget);

      await arrow(tester, LogicalKeyboardKey.arrowUp);
      expect(find.byKey(Key('selected-match-${api.id}')), findsOneWidget);

      await end(tester);
    });

    testWidgets('start over at the top when the search text changes', (
      tester,
    ) async {
      final api = logbook.createProject('acme/api');
      logbook.createProject('acme/web');
      await showApp(tester);
      await searchFor(tester, 'acme');
      await arrow(tester, LogicalKeyboardKey.arrowDown);

      await type(tester, 'acm');

      expect(find.byKey(Key('selected-match-${api.id}')), findsOneWidget);

      await end(tester);
    });

    testWidgets('skip archived projects', (tester) async {
      logbook.archiveProject(logbook.createProject('acme/old').id);
      logbook.createProject('acme/web');
      final other = logbook.createProject('other');
      await showApp(tester);
      await tester.tap(find.byTooltip('Show archived projects'));
      await tester.pumpAndSettle();
      await searchFor(tester, 'o');

      // "acme/old" is archived and "acme/web" has no "o": only "other"
      // is left to land on.
      await arrow(tester, LogicalKeyboardKey.arrowDown);
      await enter(tester);

      expect(logbook.status()!.project.id, other.id);

      await end(tester);
    });

    testWidgets('leave the text where it is, instead of moving the cursor', (
      tester,
    ) async {
      logbook.createProject('acme/api');
      logbook.createProject('acme/web');
      await showApp(tester);
      await searchFor(tester, 'acme');
      final before = tester.widget<TextField>(search).controller!.selection;

      await arrow(tester, LogicalKeyboardKey.arrowDown);

      expect(tester.widget<TextField>(search).controller!.selection, before);
      expect(searchText(tester), 'acme');

      await end(tester);
    });
  });

  group('Shift-Enter in the search field', () {
    String? cursorIn(WidgetTester tester) {
      final context = FocusManager.instance.primaryFocus?.context;
      final key = context?.findAncestorWidgetOfExactType<EditField>()?.key;
      return key is ValueKey<String> ? key.value : null;
    }

    testWidgets(
      'starts the match and puts the cursor in the note of the player',
      (tester) async {
        final web = logbook.createProject('web');
        await showApp(tester);
        await command(tester, LogicalKeyboardKey.keyK);
        await type(tester, 'web');

        await withModifier(
          tester,
          LogicalKeyboardKey.shiftLeft,
          LogicalKeyboardKey.enter,
        );

        final entry = logbook.status()!.entry;
        expect(logbook.status()!.project.id, web.id);
        expect(cursorIn(tester), 'player-note-${entry.id}');
        expect(searchText(tester), isEmpty);

        await tester.enterText(
          find.byKey(Key('player-note-${entry.id}')),
          'fix login',
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(logbook.status()!.entry.note, 'fix login');

        await end(tester);
      },
    );

    testWidgets('does the same for the project that already runs', (
      tester,
    ) async {
      final web = logbook.createProject('web');
      final entry = logbook.start(web.id);
      await showApp(tester);
      await command(tester, LogicalKeyboardKey.keyK);
      await type(tester, 'web');

      await withModifier(
        tester,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.enter,
      );

      expect(logbook.status()!.entry.id, entry.id);
      expect(cursorIn(tester), 'player-note-${entry.id}');

      await end(tester);
    });

    testWidgets('does nothing when nothing matches', (tester) async {
      logbook.createProject('web');
      await showApp(tester);
      await command(tester, LogicalKeyboardKey.keyK);
      await type(tester, 'zzz');

      await withModifier(
        tester,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.enter,
      );

      expect(logbook.status(), isNull);
      expect(searchText(tester), 'zzz');

      await end(tester);
    });
  });

  group('⌘N', () {
    testWidgets('opens the new project form with the cursor in the name', (
      tester,
    ) async {
      await showApp(tester);
      expect(find.byKey(const Key('new-project-name')), findsNothing);

      await command(tester, LogicalKeyboardKey.keyN);

      expect(find.byKey(const Key('new-project-name')), findsOneWidget);
      final context = FocusManager.instance.primaryFocus!.context!;
      expect(
        context.findAncestorWidgetOfExactType<TextField>()?.key,
        const Key('new-project-name'),
      );

      await end(tester);
    });

    testWidgets('works from the search field and keeps an open form open', (
      tester,
    ) async {
      await showApp(tester);
      await command(tester, LogicalKeyboardKey.keyK);

      await command(tester, LogicalKeyboardKey.keyN);
      await command(tester, LogicalKeyboardKey.keyN);

      expect(find.byKey(const Key('new-project-name')), findsOneWidget);

      await end(tester);
    });
  });

  group('⌘E', () {
    testWidgets('shows and hides archived projects', (tester) async {
      logbook.archiveProject(logbook.createProject('old').id);
      logbook.createProject('web');
      await showApp(tester);
      expect(find.byTooltip('Start old'), findsNothing);

      await command(tester, LogicalKeyboardKey.keyE);
      expect(find.byTooltip('Start old'), findsOneWidget);
      expect(find.byTooltip('Hide archived projects'), findsOneWidget);

      await command(tester, LogicalKeyboardKey.keyE);
      expect(find.byTooltip('Start old'), findsNothing);

      await end(tester);
    });
  });

  group('⌘D', () {
    testWidgets('switches between light and dark', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await showApp(tester);
      Brightness shown() =>
          Theme.of(tester.element(find.byType(Scaffold).first)).brightness;
      expect(shown(), Brightness.light);

      await command(tester, LogicalKeyboardKey.keyD);
      expect(shown(), Brightness.dark);

      await command(tester, LogicalKeyboardKey.keyD);
      expect(shown(), Brightness.light);

      await end(tester);
    });
  });

  group('⌘T', () {
    testWidgets('jumps the timeline back to today', (tester) async {
      final web = logbook.createProject('web');
      for (var day = 0; day < 40; day++) {
        logbook.createEntry(
          web.id,
          start: DateTime(2026, 10, 1 + day % 28, 9),
          duration: const Duration(hours: 1),
        );
      }
      await showApp(tester);
      final scrollable = find
          .descendant(
            of: find.byKey(const Key('entries')),
            matching: find.byType(Scrollable),
          )
          .first; // The timeline itself; the fields inside scroll as well.
      ScrollPosition position() =>
          tester.state<ScrollableState>(scrollable).position;
      expect(position().pixels, position().maxScrollExtent);

      await tester.drag(
        find.byKey(const Key('entries')),
        const Offset(0, 2000),
      );
      await tester.pumpAndSettle();
      expect(position().pixels, lessThan(position().maxScrollExtent));

      await command(tester, LogicalKeyboardKey.keyT);

      expect(position().pixels, position().maxScrollExtent);

      await end(tester);
    });
  });

  group('⌘.', () {
    testWidgets('stops what is running', (tester) async {
      final web = logbook.createProject('web');
      logbook.start(web.id);
      await showApp(tester);
      clock.advance(const Duration(minutes: 30));

      await command(tester, LogicalKeyboardKey.period);

      expect(logbook.status(), isNull);
      expect(
        logbook.listEntries().single.duration,
        const Duration(minutes: 30),
      );

      await end(tester);
    });

    testWidgets(
      'starts the last entry again when nothing runs, with its note',
      (tester) async {
        final web = logbook.createProject('web');
        final api = logbook.createProject('api');
        logbook.createEntry(
          web.id,
          start: DateTime(2026, 11, 26, 7),
          duration: const Duration(hours: 1),
        );
        logbook.createEntry(
          api.id,
          start: DateTime(2026, 11, 26, 8),
          duration: const Duration(hours: 1),
          note: 'write docs',
        );
        await showApp(tester);

        await command(tester, LogicalKeyboardKey.period);

        expect(logbook.status()!.project.id, api.id);
        expect(logbook.status()!.entry.note, 'write docs');

        await end(tester);
      },
    );

    testWidgets('toggles: stop, start again, stop again', (tester) async {
      final web = logbook.createProject('web');
      logbook.start(web.id);
      await showApp(tester);
      clock.advance(const Duration(minutes: 10));

      await command(tester, LogicalKeyboardKey.period);
      expect(logbook.status(), isNull);

      clock.advance(const Duration(minutes: 5));
      await command(tester, LogicalKeyboardKey.period);
      expect(logbook.status()!.project.id, web.id);

      clock.advance(const Duration(minutes: 20));
      await command(tester, LogicalKeyboardKey.period);
      expect(logbook.status(), isNull);
      expect(logbook.listEntries().map((e) => e.duration), [
        const Duration(minutes: 10),
        const Duration(minutes: 20),
      ]);

      await end(tester);
    });

    testWidgets('works while the cursor is in the search field', (
      tester,
    ) async {
      final web = logbook.createProject('web');
      logbook.start(web.id);
      await showApp(tester);
      clock.advance(const Duration(minutes: 30));
      await command(tester, LogicalKeyboardKey.keyK);
      await type(tester, 'we');

      await command(tester, LogicalKeyboardKey.period);

      expect(logbook.status(), isNull);

      await end(tester);
    });

    testWidgets(
      'tells when there is no entry yet, instead of failing silently',
      (tester) async {
        logbook.createProject('web');
        await showApp(tester);

        await command(tester, LogicalKeyboardKey.period);

        expect(
          find.text('There is no earlier entry to start again.'),
          findsOneWidget,
        );
        expect(logbook.status(), isNull);

        await end(tester);
      },
    );

    testWidgets('tells when the project of the last entry is archived', (
      tester,
    ) async {
      final web = logbook.createProject('web');
      logbook.createEntry(
        web.id,
        start: DateTime(2026, 11, 26, 8),
        duration: const Duration(hours: 1),
      );
      logbook.archiveProject(web.id);
      await showApp(tester);

      await command(tester, LogicalKeyboardKey.period);

      expect(find.textContaining('is archived'), findsOneWidget);
      expect(logbook.status(), isNull);

      await end(tester);
    });
  });

  group('the keyboard icon', () {
    Future<void> hover(WidgetTester tester) async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(
        tester.getCenter(find.byIcon(Icons.keyboard_outlined)),
      );
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
    }

    testWidgets('lists every hotkey while the mouse is over it', (
      tester,
    ) async {
      await showApp(tester);
      expect(find.text('Search projects'), findsNothing);

      await hover(tester);

      for (final hotkey in hotkeys) {
        expect(find.text(hotkey.what), findsOneWidget, reason: hotkey.what);
        expect(find.text(hotkey.keys), findsOneWidget, reason: hotkey.keys);
      }

      await end(tester);
    });

    testWidgets('names the keys the shortcuts really use', (tester) async {
      await showApp(tester);

      await hover(tester);

      expect(find.text('⌘.'), findsOneWidget);
      expect(find.text('⌘K'), findsOneWidget);
      expect(find.text('⇧↩'), findsOneWidget);
      expect(find.text('⌘N'), findsOneWidget);
      expect(find.text('⌘T'), findsOneWidget);

      await end(tester);
    });
  });
}
