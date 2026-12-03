import 'package:logbook_core/logbook_core.dart';
import 'package:material_ui/material_ui.dart';

import 'entry_row.dart';
import 'format.dart';
import 'project_picker.dart';
import 'theme.dart';

/// Adds a completed time entry; the core's [Logbook.createEntry] fits.
typedef CreateEntry = TimeEntry Function(
  int projectId, {
  required DateTime start,
  Duration? duration,
});

/// How long an entry added by hand is until its times are edited.
const _addedLength = Duration(minutes: 30);

/// The timeline: days with sticky headers, their entries and the breaks
/// between them, earliest first. Renders the core's day view as it is.
/// Under the last entry of each day, where an entry added by hand appears,
/// a quiet button adds one.
///
/// It starts scrolled to the bottom and scrolls back there whenever a new
/// entry appears at the end. Loading earlier days keeps what is on screen
/// in place.
class EntriesPanel extends StatefulWidget {
  const EntriesPanel({
    super.key,
    required this.days,
    required this.onLoadEarlier,
    required this.onExtendPrevious,
    required this.onStartNextEarlier,
    required this.onCreate,
    required this.onUpdate,
    required this.onDelete,
    required this.onPlay,
    required this.onRevealDay,
    required this.projects,
    this.scrollToEnd,
  });

  final List<Day> days;
  final VoidCallback onLoadEarlier;

  /// Called with the ID of the entry after the break.
  final void Function(int nextEntryId) onExtendPrevious;

  /// Called with the ID of the entry after the break.
  final void Function(int nextEntryId) onStartNextEarlier;

  /// Adds a time entry by hand.
  final CreateEntry onCreate;

  /// Saves an edit of a time entry.
  final UpdateEntry onUpdate;

  /// Deletes the time entry with the given ID.
  final void Function(int id) onDelete;

  /// Starts the project with the given ID, keeping the given note.
  final void Function(int projectId, String? note) onPlay;

  /// Called with a day the timeline is about to jump to, so that it is
  /// loaded.
  final void Function(DateTime day) onRevealDay;

  /// The projects an entry can be moved to.
  final List<Project> projects;

  /// Tells the timeline to scroll to its end, which is today, whenever it
  /// notifies.
  final Listenable? scrollToEnd;

  @override
  State<EntriesPanel> createState() => _EntriesPanelState();
}

class _EntriesPanelState extends State<EntriesPanel> {
  final _scroll = ScrollController();

  /// Keys of the days, to scroll to them.
  final _dayKeys = <DateTime, GlobalKey>{};

  /// The day to jump to once the list shows the edit that moved an entry
  /// there.
  DateTime? _reveal;

  /// The entry just added by hand, whose start field takes the focus when
  /// its row first appears.
  int? _added;

  /// Asks for a project and adds an entry on it to [day], where the day's
  /// last entry ends, so that its times are then edited in its row.
  Future<void> _addEntry(Day day) async {
    final project = await pickProject(context, projects: widget.projects);
    if (project == null || !mounted) return;
    try {
      final entry = widget.onCreate(
        project.id,
        start: _freeStart(day),
        duration: _addedLength,
      );
      setState(() => _added = entry.id);
    } on LogbookException catch (e) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// Where an entry added to [day] starts: at the latest end of the day's
  /// entries if that is still on the day, otherwise at nine in the morning.
  static DateTime _freeStart(Day day) {
    final date = day.date;
    final nextDay = DateTime(date.year, date.month, date.day + 1);
    DateTime? latest;
    for (final item in day.entries) {
      final end = item.entry.end!;
      if (latest == null || end.isAfter(latest)) latest = end;
    }
    return latest != null && latest.isBefore(nextDay)
        ? latest
        : DateTime(date.year, date.month, date.day, 9);
  }

  @override
  void initState() {
    super.initState();
    widget.scrollToEnd?.addListener(_jumpToEnd);
    _scrollToBottom();
  }

  void _jumpToEnd() => _scrollToBottom();

  @override
  void didUpdateWidget(EntriesPanel old) {
    super.didUpdateWidget(old);
    if (_reveal case final day?) {
      _reveal = null;
      _scrollToDay(day);
    } else if (_lastEntryId(widget.days) != _lastEntryId(old.days)) {
      _scrollToBottom();
    } else if (_firstDate(widget.days) != _firstDate(old.days) &&
        _scroll.hasClients) {
      _keepInPlace(_scroll.position.maxScrollExtent);
    }
  }

  @override
  void dispose() {
    widget.scrollToEnd?.removeListener(_jumpToEnd);
    _scroll.dispose();
    super.dispose();
  }

  bool _shows(int entryId) => widget.days.any(
    (day) => day.entries.any((item) => item.entry.id == entryId),
  );

  static int? _lastEntryId(List<Day> days) {
    for (final day in days.reversed) {
      if (day.entries.isNotEmpty) return day.entries.last.entry.id;
    }
    return null;
  }

  static DateTime? _firstDate(List<Day> days) => days.firstOrNull?.date;

  /// Forces the view to the end once laid out. The extent of lazily built
  /// rows is an estimate until they are built, so it keeps jumping, one
  /// frame at a time, until the end has held still for a whole frame. The
  /// cap only guards against a layout that never settles.
  void _scrollToBottom({int framesLeft = 60, bool settling = false}) {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        final position = _scroll.position;
        final atEnd = position.pixels == position.maxScrollExtent;
        if (atEnd && settling) return;
        if (!atEnd) _scroll.jumpTo(position.maxScrollExtent);
        if (framesLeft > 1) {
          _scrollToBottom(framesLeft: framesLeft - 1, settling: atEnd);
        }
      })
      ..scheduleFrame();
  }

  /// Brings the top of [day] into view. Like [_scrollToBottom] it repeats for
  /// a few frames, since the extent of lazily built rows is an estimate.
  void _scrollToDay(DateTime day, {int framesLeft = 5}) {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted) return;
        final context = _dayKeys[day]?.currentContext;
        if (context != null && context.mounted) {
          Scrollable.ensureVisible(context);
        }
        if (framesLeft > 1) _scrollToDay(day, framesLeft: framesLeft - 1);
      })
      ..scheduleFrame();
  }

  /// Moves down by what was added above, so the visible rows stay put.
  void _keepInPlace(double oldMaxExtent) {
    final oldPixels = _scroll.position.pixels;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final added = _scroll.position.maxScrollExtent - oldMaxExtent;
      if (added > 0) _scroll.jumpTo(oldPixels + added);
    });
  }

  @override
  Widget build(BuildContext context) {
    // The added entry's row takes the focus when it is first built, in this
    // frame; later rebuilds of the row must not take it again.
    if (_added case final id? when _shows(id)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_added == id) _added = null;
      });
    }
    return _traversal(context);
  }

  Widget _traversal(BuildContext context) => FocusTraversalGroup(
    // Tab goes through an entry's fields in the order they are written, not
    // by screen position.
    policy: WidgetOrderTraversalPolicy(),
    child: _timeline(context),
  );

  Widget _timeline(BuildContext context) => CustomScrollView(
    key: const Key('entries'),
    controller: _scroll,
    slivers: [
      SliverToBoxAdapter(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.only(top: 16),
            child: OutlinedButton(
              onPressed: widget.onLoadEarlier,
              style: pillButtonStyle(
                context,
                foreground: LogbookColors.of(context).muted,
              ),
              child: const Text('Load earlier'),
            ),
          ),
        ),
      ),
      for (final day in widget.days)
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          sliver: SliverMainAxisGroup(
            key: _dayKeys.putIfAbsent(day.date, GlobalKey.new),
            slivers: [
              PinnedHeaderSliver(child: _DayHeader(day)),
              if (day.items.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: Text(
                      'Nothing tracked yet.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: LogbookColors.of(context).muted),
                    ),
                  ),
                ),
              SliverList.builder(
                itemCount: day.items.length,
                itemBuilder: (context, index) => _ContentWidth(
                  child: switch (day.items[index]) {
                    final DayEntry entry => EntryRow(
                      key: ValueKey(entry.entry.id),
                      item: entry,
                      onUpdate: widget.onUpdate,
                      onDelete: widget.onDelete,
                      onPlay: widget.onPlay,
                      projects: widget.projects,
                      focusStart: entry.entry.id == _added,
                      lastDay: widget.days.last.date,
                      onMovedToDay: (day) {
                        _reveal = day;
                        widget.onRevealDay(day);
                      },
                    ),
                    final Break item => _BreakRow(
                      item,
                      onExtendPrevious: () =>
                          widget.onExtendPrevious(item.nextEntryId),
                      onStartNextEarlier: () =>
                          widget.onStartNextEarlier(item.nextEntryId),
                    ),
                  },
                ),
              ),
              SliverToBoxAdapter(
                child: _ContentWidth(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _AddButton(
                      key: Key('add-entry-${_isoDate(day.date)}'),
                      start: _freeStart(day),
                      onPressed: () => _addEntry(day),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      // Room for the floating player.
      const SliverToBoxAdapter(child: SizedBox(height: 120)),
    ],
  );
}

/// Keeps rows to the column width of the mockup, centred.
class _ContentWidth extends StatelessWidget {
  const _ContentWidth({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 780),
      child: child,
    ),
  );
}

String _isoDate(DateTime date) => date.toIso8601String().substring(0, 10);

class _DayHeader extends StatelessWidget {
  const _DayHeader(this.day);

  final Day day;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: LogbookColors.of(context).background,
    child: _ContentWidth(
      child: Container(
        margin: const EdgeInsets.only(top: 18, bottom: 10),
        padding: const EdgeInsets.only(bottom: 9),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: LogbookColors.of(context).line),
          ),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            _dayTitle(context),
            // A short accent bar sits on the line, under the start of the
            // date.
            Positioned(
              left: 0,
              bottom: -10,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: LogbookColors.of(context).accent,
                  borderRadius: BorderRadius.circular(3),
                ),
                child: const SizedBox(width: 56, height: 3),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _dayTitle(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textBaseline: TextBaseline.alphabetic,
    children: [
      Flexible(
        child: Text(
          day.isToday
              ? '${formatDate(day.date)} · Today'
              : formatDate(day.date),
          overflow: TextOverflow.ellipsis,
          style: dateStyle(),
        ),
      ),
      const SizedBox(width: 12),
      Text(
        '${formatLength(day.total)} tracked',
        style: TextStyle(
          color: LogbookColors.of(context).muted,
          fontWeight: FontWeight.w500,
        ),
      ),
    ],
  );
}

/// The quiet button under the last entry of a day. It names where the
/// added entry starts, so that it is clear where it will appear.
class _AddButton extends StatelessWidget {
  const _AddButton({super.key, required this.start, required this.onPressed});

  final DateTime start;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: onPressed,
    icon: const Icon(Icons.add_rounded, size: 16),
    label: Text('Add entry from ${formatTime(start)}'),
    style: TextButton.styleFrom(
      foregroundColor: LogbookColors.of(context).muted,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      // From the theme, which carries the interface font.
      textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 13),
    ),
  );
}

class _BreakRow extends StatelessWidget {
  const _BreakRow(
    this.item, {
    required this.onExtendPrevious,
    required this.onStartNextEarlier,
  });

  final Break item;
  final VoidCallback onExtendPrevious;
  final VoidCallback onStartNextEarlier;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
    child: Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${formatLength(item.length)} break',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '${formatTime(item.start)} – ${formatTime(item.end)}',
                style: TextStyle(color: LogbookColors.of(context).muted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        _BreakButton(
          icon: Icons.arrow_upward_rounded,
          label: 'Extend previous',
          onPressed: onExtendPrevious,
        ),
        const SizedBox(width: 8),
        _BreakButton(
          icon: Icons.arrow_downward_rounded,
          label: 'Start next earlier',
          onPressed: onStartNextEarlier,
        ),
      ],
    ),
  );
}

class _BreakButton extends StatelessWidget {
  const _BreakButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onPressed,
    icon: Icon(icon, size: 14),
    label: Text(label),
    style: pillButtonStyle(
      context,
      foreground: LogbookColors.of(context).text,
      fontSize: 12.5,
      compact: true,
    ),
  );
}
