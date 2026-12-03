import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logbook_app/src/app.dart';
import 'package:logbook_app/src/sounds.dart';
import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:logbook_sqlite/logbook_sqlite.dart';
import 'package:material_ui/material_ui.dart';

/// Remembers what it was asked to play instead of playing it.
final class RecordingSoundPlayer implements SoundPlayer {
  final played = <Cue>[];
  var silenced = 0;

  @override
  void play(Cue sound) => played.add(sound);

  @override
  void silence() => silenced++;
}

void main() {
  late FakeClock clock;
  late Logbook logbook;
  late RecordingSoundPlayer sounds;
  late int projectId;

  setUp(() {
    clock = FakeClock(DateTime(2026, 11, 26, 9, 0, 10));
    logbook = Logbook(store: InMemoryStore(), clock: clock);
    sounds = RecordingSoundPlayer();
    projectId = logbook.createProject('web').id;
  });

  tearDown(() => logbook.dispose());

  Future<void> showApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(LogbookApp(logbook: logbook, sounds: sounds));
  }

  /// The core announces a change asynchronously: the first frame delivers
  /// the announcement, the second shows what it changed.
  Future<void> showChange(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
  }

  testWidgets('the first start of all plays the start light', (tester) async {
    await showApp(tester);

    logbook.start(projectId);
    await tester.pump();

    expect(sounds.played, [Cue.start]);
  });

  testWidgets('a start after a short break only clicks', (tester) async {
    // It ended 19 minutes before the start at 9:00.
    logbook.createEntry(
      projectId,
      start: DateTime(2026, 11, 26, 8),
      end: DateTime(2026, 11, 26, 8, 41),
    );
    await showApp(tester);

    logbook.start(projectId);
    await tester.pump();

    expect(sounds.played, [Cue.switchEntry]);
  });

  testWidgets(
    'a start 20 minutes after the last past entry plays the start light, '
    'whatever is planned for later',
    (tester) async {
      logbook.createEntry(
        projectId,
        start: DateTime(2026, 11, 26, 8),
        end: DateTime(2026, 11, 26, 8, 40),
      );
      logbook.createEntry(
        projectId,
        start: DateTime(2026, 11, 26, 8, 50),
        end: DateTime(2026, 11, 26, 15),
      );
      await showApp(tester);

      logbook.start(projectId);
      await tester.pump();

      expect(sounds.played, [Cue.start]);
    },
  );

  testWidgets('starting another project while one runs clicks', (tester) async {
    final other = logbook.createProject('docs').id;
    await showApp(tester);
    logbook.start(projectId);
    await tester.pump();

    logbook.start(other);
    await tester.pump();

    expect(sounds.played, [Cue.start, Cue.switchEntry]);
  });

  testWidgets('stopping plays the resolving chord', (tester) async {
    await showApp(tester);
    logbook.start(projectId);
    await tester.pump();
    clock.advance(const Duration(minutes: 30));

    await tester.tap(find.byTooltip('Stop'));
    await tester.pump();

    expect(sounds.played, [Cue.start, Cue.stop]);
  });

  testWidgets(
    'switching within the same minute clicks, though SQLite gives the new '
    'entry the ID of the dropped one',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('logbook_sounds');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = SqliteStore.open('${dir.path}/logbook.sqlite');
      addTearDown(store.close);
      final real = Logbook(store: store, clock: clock);
      addTearDown(real.dispose);
      final web = real.createProject('web').id;
      final docs = real.createProject('docs').id;
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(LogbookApp(logbook: real, sounds: sounds));

      real.start(web);
      await tester.pump();
      real.start(docs);
      await tester.pump();

      expect(sounds.played, [Cue.start, Cue.switchEntry]);
    },
  );

  testWidgets('opening the app while something runs is silent', (tester) async {
    logbook.start(projectId);

    await showApp(tester);
    await tester.pump();

    expect(sounds.played, isEmpty);
  });

  testWidgets('a new note for what runs is silent', (tester) async {
    await showApp(tester);
    logbook.start(projectId);
    await tester.pump();

    logbook.start(projectId, note: 'review');
    await tester.pump();
    logbook.updateEntry(logbook.status()!.entry.id, note: 'release');
    await tester.pump();

    expect(sounds.played, [Cue.start]);
  });

  testWidgets('the music note mutes the sounds until it is pressed again', (
    tester,
  ) async {
    await showApp(tester);

    await tester.tap(find.byTooltip('Mute sounds'));
    await tester.pump();
    expect(sounds.silenced, 1, reason: 'what plays is cut off');
    logbook.start(projectId);
    await tester.pump();
    expect(sounds.played, isEmpty);

    await tester.tap(find.byTooltip('Turn sounds on'));
    await tester.pump();
    logbook.stop();
    await tester.pump();
    expect(sounds.played, [Cue.stop]);
  });

  testWidgets('each change shows its animation at the player, muted or not', (
    tester,
  ) async {
    final other = logbook.createProject('docs').id;
    await showApp(tester);
    await tester.tap(find.byTooltip('Mute sounds'));
    await tester.pump();

    logbook.start(projectId);
    await showChange(tester);
    expect(find.byKey(const Key('cue-start')), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byKey(const Key('cue-start')), findsNothing);

    logbook.start(other);
    await showChange(tester);
    expect(find.byKey(const Key('cue-switch')), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byKey(const Key('cue-switch')), findsNothing);

    logbook.stop();
    await showChange(tester);
    expect(find.byKey(const Key('cue-stop')), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byKey(const Key('cue-stop')), findsNothing);
    expect(sounds.played, isEmpty);
  });

  testWidgets('a refused start is silent', (tester) async {
    logbook.archiveProject(projectId);
    await showApp(tester);

    expect(() => logbook.start(projectId), throwsA(isA<LogbookException>()));
    await tester.pump();

    expect(sounds.played, isEmpty);
  });

  testWidgets('stopping within the minute plays the chord, though the '
      'zero-minute entry is dropped', (tester) async {
    await showApp(tester);
    logbook.start(projectId);
    await tester.pump();

    expect(logbook.stop(), isNull);
    await tester.pump();

    expect(sounds.played, [Cue.start, Cue.stop]);
  });

  testWidgets('a quick switch replaces the start light with the ring', (
    tester,
  ) async {
    final other = logbook.createProject('docs').id;
    await showApp(tester);
    logbook.start(projectId);
    await showChange(tester);

    logbook.start(other);
    await showChange(tester);

    expect(find.byKey(const Key('cue-start')), findsNothing);
    expect(find.byKey(const Key('cue-switch')), findsOneWidget);
  });

  testWidgets('deleting the running entry plays the resolving chord too', (
    tester,
  ) async {
    await showApp(tester);
    final running = logbook.start(projectId);
    await tester.pump();

    logbook.deleteEntry(running.id);
    await tester.pump();

    expect(sounds.played, [Cue.start, Cue.stop]);
  });
}
