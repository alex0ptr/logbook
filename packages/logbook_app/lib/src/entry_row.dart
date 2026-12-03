import 'package:logbook_core/logbook_core.dart';
import 'package:material_ui/material_ui.dart';

import 'edit_field.dart';
import 'format.dart';
import 'project_picker.dart';
import 'theme.dart';

/// Applies an edit to the entry with the given ID; the core's
/// [Logbook.updateEntry] fits.
typedef UpdateEntry = TimeEntry Function(
  int id, {
  DateTime? start,
  DateTime? end,
  Duration? duration,
  String? note,
  int? projectId,
});

const _figures = TextStyle(
  fontSize: 13,
  fontFeatures: [FontFeature.tabularFigures()],
);

/// What the menu of an entry offers besides editing its fields.
enum _EntryAction { changeProject, changeDay, delete }

/// One time entry of the timeline. Every field is edited in place and saved
/// as soon as it is confirmed.
class EntryRow extends StatelessWidget {
  const EntryRow({
    super.key,
    required this.item,
    required this.onUpdate,
    required this.onDelete,
    required this.onPlay,
    required this.lastDay,
    required this.onMovedToDay,
    required this.projects,
    this.focusStart = false,
  });

  final DayEntry item;
  final UpdateEntry onUpdate;

  /// Called with the ID of the entry to delete.
  final void Function(int id) onDelete;

  /// Called with the ID of the project to start and the note of this entry,
  /// which the new entry keeps.
  final void Function(int projectId, String? note) onPlay;

  /// The latest day an entry can be moved to.
  final DateTime lastDay;

  /// Called after the entry was moved to [day], so the timeline can show it.
  final void Function(DateTime day) onMovedToDay;

  /// The projects an entry can be booked on.
  final List<Project> projects;

  /// Whether the start field takes the focus when the row first appears, as
  /// it does for an entry that was just added by hand.
  final bool focusStart;

  Future<void> _pickProject(BuildContext context) async {
    final project = await pickProject(
      context,
      projects: projects,
      currentId: item.project.id,
    );
    if (project != null && project.id != item.project.id) {
      onUpdate(item.entry.id, projectId: project.id);
    }
  }

  Future<void> _pickDay(BuildContext context) async {
    final entry = item.entry;
    final day = await showDatePicker(
      context: context,
      initialDate: entry.start,
      firstDate: DateTime(2000),
      lastDate: lastDay,
    );
    if (day == null || !context.mounted) return;
    // The time of day stays, so this is an edit of the start alone.
    onUpdate(
      entry.id,
      start: DateTime(
        day.year,
        day.month,
        day.day,
        entry.start.hour,
        entry.start.minute,
      ),
    );
    onMovedToDay(day);
  }

  /// What is wrong with this entry, if anything: it is allowed, but flagged.
  List<String> get _warnings {
    final overlap = item.overlap;
    final end = item.entry.end!;
    return [
      if (overlap != null)
        'Overlaps ${overlap.project.name} by ${formatLength(overlap.length)}',
      if (item.endsOnLaterDay)
        'Ends on ${formatDate(end)} at ${formatTime(end)}',
    ];
  }

  @override
  Widget build(BuildContext context) {
    final entry = item.entry;
    final warnings = _warnings;
    final flagged = warnings.isNotEmpty;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: flagged
            ? LogbookColors.of(context).badSoft
            : LogbookColors.of(context).card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: flagged
              ? tint(LogbookColors.of(context).bad, 0.55)
              : LogbookColors.of(context).line,
        ),
        boxShadow: flagged
            ? [
                BoxShadow(
                  color: tint(LogbookColors.of(context).bad, 0.25),
                  blurRadius: 22,
                  spreadRadius: -16,
                  offset: const Offset(0, 10),
                ),
              ]
            : LogbookColors.of(context).entryShadow,
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: ColoredBox(
              key: Key('rail-${entry.id}'),
              color: Color(item.groupColor ?? item.project.color),
              child: const SizedBox(width: 4, height: 36),
            ),
          ),
          const SizedBox(width: 10),
          IconButton(
            key: Key('play-${entry.id}'),
            tooltip: 'Start ${item.project.name}',
            icon: const Icon(Icons.play_arrow_rounded),
            color: tint(Color(item.project.color), 0.85),
            // A round tint of the project's color shows under the pointer.
            hoverColor: tint(Color(item.project.color), 0.16),
            onPressed: item.project.archived
                ? null
                : () => onPlay(item.project.id, entry.note),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: item.project.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (item.project.description case final description?)
                        TextSpan(
                          text: '  $description',
                          style: TextStyle(
                            fontSize: 12,
                            color: LogbookColors.of(context).muted,
                          ),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                EditField(
                  key: Key('note-${entry.id}'),
                  value: entry.note ?? '',
                  hint: 'Add a note',
                  maxLength: 256,
                  onCommit: (text) => onUpdate(entry.id, note: text),
                ),
                if (flagged)
                  Column(
                    key: Key('warning-${entry.id}'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final warning in warnings)
                        Text(
                          warning,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: LogbookColors.of(context).bad,
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          if (entry.externalIds.isNotEmpty) ...[
            const SizedBox(width: 10),
            // The IDs are only shown, there is nothing to do with them here.
            Tooltip(
              key: Key('external-ids-${entry.id}'),
              message: entry.externalIds.join('\n'),
              child: Icon(
                Icons.info_outline_rounded,
                size: 18,
                color: LogbookColors.of(context).muted,
              ),
            ),
          ],
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              EditField(
                key: Key('start-${entry.id}'),
                value: formatTime(entry.start),
                autofocus: focusStart,
                width: 64,
                textAlign: TextAlign.end,
                style: _figures.copyWith(fontWeight: FontWeight.w600),
                onCommit: (text) =>
                    onUpdate(entry.id, start: withTimeOfDay(entry.start, text)),
              ),
              EditField(
                key: Key('duration-${entry.id}'),
                value: formatDuration(entry.duration),
                width: 64,
                textAlign: TextAlign.end,
                style: _figures.copyWith(
                  color: LogbookColors.of(context).muted,
                  fontWeight: FontWeight.w500,
                ),
                onCommit: (text) =>
                    onUpdate(entry.id, duration: parseDuration(text)),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (daysLater(entry.start, entry.end!) > 0)
                    Text(
                      '+${daysLater(entry.start, entry.end!)}d',
                      style: TextStyle(
                        fontSize: 12,
                        color: LogbookColors.of(context).muted,
                      ),
                    ),
                  EditField(
                    key: Key('end-${entry.id}'),
                    value: formatTime(entry.end!),
                    width: 64,
                    textAlign: TextAlign.end,
                    style: _figures.copyWith(fontWeight: FontWeight.w600),
                    onCommit: (text) => onUpdate(
                      entry.id,
                      end: withTimeOfDay(entry.end!, text),
                    ),
                  ),
                ],
              ),
            ],
          ),
          PopupMenuButton<_EntryAction>(
            key: Key('menu-${entry.id}'),
            tooltip: 'More',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (action) => switch (action) {
              _EntryAction.changeProject => _pickProject(context),
              _EntryAction.changeDay => _pickDay(context),
              _EntryAction.delete => onDelete(entry.id),
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: _EntryAction.changeProject,
                child: Text('Change project…'),
              ),
              PopupMenuItem(
                value: _EntryAction.changeDay,
                child: Text('Change day…'),
              ),
              PopupMenuItem(value: _EntryAction.delete, child: Text('Delete')),
            ],
          ),
        ],
      ),
    );
  }
}
