import 'dart:async';

import 'package:logbook_core/logbook_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'connect_claude.dart';
import 'cue_animation.dart';
import 'hotkeys.dart';
import 'entries_panel.dart';
import 'player.dart';
import 'projects_panel.dart';
import 'sounds.dart';
import 'tracking_cues.dart';
import 'split_view.dart';
import 'theme.dart';

/// The single screen of Logbook.
class LogbookApp extends StatefulWidget {
  const LogbookApp({
    super.key,
    required this.logbook,
    this.sounds = const SilentSoundPlayer(),
    this.log = const NoLog(),
    this.mcp,
  });

  final Logbook logbook;

  /// Makes starting, switching and stopping heard.
  final SoundPlayer sounds;

  /// Where the screen tells what it does, e.g. which cue a change got.
  final LogbookLog log;

  /// Where the running MCP API is, for the command that adds it to Claude
  /// Code; null while the API does not run.
  final McpEndpoint? mcp;

  @override
  State<LogbookApp> createState() => _LogbookAppState();
}

class _LogbookAppState extends State<LogbookApp> {
  /// The theme the user switched to for this session; null follows the
  /// system.
  ThemeMode _mode = ThemeMode.system;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Logbook',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    themeMode: _mode,
    home: HomeScreen(
      logbook: widget.logbook,
      sounds: widget.sounds,
      log: widget.log,
      mcp: widget.mcp,
      onToggleTheme: (current) => setState(
        () => _mode = current == Brightness.dark
            ? ThemeMode.light
            : ThemeMode.dark,
      ),
    ),
  );
}

/// Rebuilds from the core's change stream, so every write shows up at once,
/// whoever made it.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.logbook,
    required this.onToggleTheme,
    required this.sounds,
    required this.log,
    this.mcp,
  });

  final Logbook logbook;

  /// Makes starting, switching and stopping heard.
  final SoundPlayer sounds;

  /// Where the screen tells what it does.
  final LogbookLog log;

  /// Called with the brightness shown now, to switch to the other one.
  final void Function(Brightness current) onToggleTheme;

  /// Where the running MCP API is; null hides the way to connect Claude.
  final McpEndpoint? mcp;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// How many days the timeline loads; "Load earlier" adds as many again.
  static const _dayStep = 60;

  late final StreamSubscription<void> _changes;

  /// What tracking did last, for the player to animate.
  final _cues = ValueNotifier<CueEvent?>(null);

  /// Whether tracking is heard. It is on whenever the app starts.
  var _soundsOn = true;

  /// Tells what each change did to tracking.
  late final TrackingCues _trackingCues;

  /// Rebuilds at each full minute by the core's clock, so that the day
  /// totals tick and a new day appears at midnight. Timers stand still while
  /// the Mac sleeps, so it also rebuilds whenever the app is back.
  Timer? _minute;
  late final AppLifecycleListener _lifecycle;
  var _dayCount = _dayStep;
  var _search = '';
  var _showArchived = false;

  /// The search field is owned here, so that ⌘F can reach it from anywhere
  /// in the window.
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'project search');

  /// Whether the new project form is open. It is here so that ⌘N can open
  /// it.
  var _creating = false;

  /// The note field of the player, which Shift-Enter in the search moves
  /// the cursor to.
  final _noteFocus = FocusNode(debugLabel: 'player note');

  /// Bumped to tell the timeline to jump to today.
  final _jumpToToday = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    // Made before the first change, so that opening the app makes no sound.
    _trackingCues = TrackingCues(widget.logbook, log: widget.log);
    _changes = widget.logbook.changes.listen((_) {
      _cue();
      setState(() {});
    });
    _lifecycle = AppLifecycleListener(onShow: _tick, onResume: _tick);
    _scheduleMinute();
  }

  void _scheduleMinute() {
    _minute?.cancel();
    _minute = Timer(widget.logbook.untilNextMinute(), _tick);
  }

  void _tick() {
    setState(() {});
    _scheduleMinute();
  }

  /// Marks what the last change did to tracking: the player animates it,
  /// and it is heard unless the sounds are muted.
  void _cue() {
    final cue = _trackingCues.next();
    if (cue == null) return;
    _cues.value = CueEvent(cue);
    if (_soundsOn) widget.sounds.play(cue);
  }

  /// Mutes the sounds, cutting off what plays, or turns them on again.
  void _toggleSounds() {
    if (_soundsOn) widget.sounds.silence();
    setState(() => _soundsOn = !_soundsOn);
    widget.log.debug('sounds_toggled', {'on': _soundsOn});
  }

  /// Loads the timeline back to [day] if it does not reach that far yet.
  void _loadDay(DateTime day) {
    final today = widget.logbook.recentDays(1).single.date;
    final needed = (today.difference(day).inHours / 24).round() + 1;
    if (needed <= _dayCount) return;
    setState(() => _dayCount = (needed + _dayStep - 1) ~/ _dayStep * _dayStep);
  }

  @override
  void dispose() {
    _minute?.cancel();
    _lifecycle.dispose();
    _changes.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    _noteFocus.dispose();
    _jumpToToday.dispose();
    _cues.dispose();
    super.dispose();
  }

  /// Starts the project and puts the cursor in the note of the player. The
  /// player only has a note field once the project runs, so this waits for
  /// the screen to be rebuilt.
  void _startToNote(int projectId) {
    widget.logbook.start(projectId);
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _noteFocus.requestFocus())
      // If the project was running already nothing rebuilds, so ask for a
      // frame that the callback can ride on.
      ..scheduleFrame();
  }

  /// Stops what is running, or, when nothing runs, starts the last entry
  /// again. A refusal, e.g. for an archived project, is shown as a message,
  /// since a key press has nowhere else to say it.
  void _stopOrResume() {
    final logbook = widget.logbook;
    try {
      if (logbook.status() != null) {
        logbook.stop();
      } else {
        logbook.resume();
      }
    } on LogbookException catch (e) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// Puts the cursor in the search field with its text selected, so that
  /// typing replaces the last search.
  void _focusSearch() {
    _searchFocus.requestFocus();
    _searchController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _searchController.text.length,
    );
  }

  @override
  Widget build(BuildContext context) {
    final logbook = widget.logbook;
    final status = logbook.status();
    // What an entry can be booked on: archived projects are left out.
    final projects = logbook.listProjects();
    final blocks = logbook.projectBlocks(
      includeArchived: _showArchived,
      search: _search,
    );
    // These work wherever the cursor is, except in a field that uses the
    // same keys itself. ⌘K is the usual key for a quick switcher and ⌘F the
    // usual key for finding. The autofocus gives the shortcuts a focused
    // widget to start from when nothing else has the cursor. The list in
    // hotkeys.dart is what the help shows, so keep the two in step.
    return CallbackShortcuts(
      bindings: {
        for (final key in [LogicalKeyboardKey.keyK, LogicalKeyboardKey.keyF])
          SingleActivator(key, meta: true): _focusSearch,
        const SingleActivator(LogicalKeyboardKey.keyN, meta: true): () =>
            setState(() => _creating = true),
        const SingleActivator(LogicalKeyboardKey.keyE, meta: true): () =>
            setState(() => _showArchived = !_showArchived),
        const SingleActivator(LogicalKeyboardKey.keyD, meta: true): () =>
            widget.onToggleTheme(Theme.of(context).brightness),
        const SingleActivator(LogicalKeyboardKey.keyT, meta: true): () =>
            _jumpToToday.value++,
        const SingleActivator(LogicalKeyboardKey.period, meta: true):
            _stopOrResume,
      },
      child: Focus(
        autofocus: true,
        child: _screen(context, blocks, status, projects),
      ),
    );
  }

  Widget _screen(
    BuildContext context,
    List<ProjectBlock> blocks,
    TimerStatus? status,
    List<Project> projects,
  ) {
    final logbook = widget.logbook;
    return Scaffold(
      body: SplitView(
        start: ProjectsPanel(
          searchController: _searchController,
          searchFocus: _searchFocus,
          blocks: blocks,
          runningProjectId: status?.project.id,
          showArchived: _showArchived,
          onSearch: (text) => setState(() => _search = text),
          onShowArchived: (show) => setState(() => _showArchived = show),
          creating: _creating,
          onCreatingChanged: (open) => setState(() => _creating = open),
          onCreate: logbook.createProject,
          onUpdate: logbook.updateProject,
          onArchive: logbook.archiveProject,
          onRestore: logbook.restoreProject,
          onGroupColor: logbook.setGroupColor,
          usageOf: logbook.usage,
          onMoveBlock: (key, before) => logbook.moveBlock(key, before: before),
          onStart: logbook.start,
          onStartToNote: _startToNote,
        ),
        end: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _AppBar(
              soundsOn: _soundsOn,
              onToggleSounds: _toggleSounds,
              onToggleTheme: () =>
                  widget.onToggleTheme(Theme.of(context).brightness),
              onConnectClaude: switch (widget.mcp) {
                final mcp? => () => showConnectClaude(
                  context,
                  endpoint: mcp,
                  log: widget.log,
                ),
                null => null,
              },
            ),
            Expanded(child: _timeline(logbook, projects)),
          ],
        ),
      ),
    );
  }

  Widget _timeline(Logbook logbook, List<Project> projects) => Stack(
    children: [
      Positioned.fill(
        child: EntriesPanel(
          days: logbook.recentDays(_dayCount),
          onLoadEarlier: () => setState(() => _dayCount += _dayStep),
          onExtendPrevious: logbook.extendPreviousEntry,
          onStartNextEarlier: logbook.startNextEntryEarlier,
          onCreate: logbook.createEntry,
          onUpdate: logbook.updateEntry,
          onDelete: logbook.deleteEntry,
          onPlay: (projectId, note) => logbook.start(projectId, note: note),
          onRevealDay: _loadDay,
          projects: projects,
          scrollToEnd: _jumpToToday,
        ),
      ),
      Positioned(
        left: 24,
        right: 24,
        bottom: 20,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Player(logbook: logbook, cues: _cues, noteFocus: _noteFocus),
          ),
        ),
      ),
    ],
  );
}

/// The controls of the app itself, at the top right of the window: the
/// shortcuts, the sounds, the theme and connecting Claude.
class _AppBar extends StatelessWidget {
  const _AppBar({
    required this.soundsOn,
    required this.onToggleSounds,
    required this.onToggleTheme,
    required this.onConnectClaude,
  });

  final bool soundsOn;
  final VoidCallback onToggleSounds;
  final VoidCallback onToggleTheme;

  /// Shows how to add Logbook to Claude Code; null hides the button.
  final VoidCallback? onConnectClaude;

  @override
  Widget build(BuildContext context) {
    final colors = LogbookColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final style = IconButton.styleFrom(foregroundColor: colors.muted);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          const HotkeyHelp(),
          IconButton(
            tooltip: soundsOn ? 'Mute sounds' : 'Turn sounds on',
            onPressed: onToggleSounds,
            icon: Icon(
              soundsOn ? Icons.music_note_outlined : Icons.music_off_outlined,
            ),
            style: style,
          ),
          IconButton(
            tooltip: dark ? 'Switch to light mode' : 'Switch to dark mode',
            onPressed: onToggleTheme,
            icon: Icon(
              dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            ),
            style: style,
          ),
          if (onConnectClaude case final onPressed?)
            IconButton(
              tooltip: 'Connect Claude Code',
              onPressed: onPressed,
              icon: const Icon(Icons.smart_toy_outlined),
              style: style,
            ),
        ],
      ),
    );
  }
}
