import 'domain.dart';

/// One local calendar day of the timeline, as the screen shows it.
final class Day {
  /// The day starting at [date] with its [entries], ordered by start, then
  /// by end. The breaks between them are derived here.
  Day(
    this.date,
    List<DayEntry> entries, {
    this.isToday = false,
    this.running = Duration.zero,
  }) : items = _withBreaksAndOverlaps(entries);

  /// Midnight at the start of the day, in local time.
  final DateTime date;

  /// Whether this is the current day by the core's clock.
  final bool isToday;

  /// The elapsed whole minutes of the running entry if it started on this
  /// day, otherwise zero.
  final Duration running;

  /// The day's completed entries in order, with a [Break] wherever more than
  /// one minute passes between the latest end so far and the next start.
  final List<DayItem> items;

  /// The completed entries starting on this day, by start, then by end.
  Iterable<DayEntry> get entries => items.whereType<DayEntry>();

  /// The summed length of the day's entries and its [running] time, each
  /// counted fully for this day even if it ends on a later one.
  Duration get total =>
      entries.fold(running, (sum, e) => sum + e.entry.duration);

  /// The break right before the entry with [entryId], if there is one.
  Break? breakBefore(int entryId) {
    for (final item in items) {
      if (item is Break && item.nextEntryId == entryId) return item;
    }
    return null;
  }

  /// The break right before the [running] entry, which is not among the
  /// day's entries: the gap between the latest end of the entries starting
  /// by its start and that start, if it is a break.
  Break? breakBeforeRunning(TimeEntry running) {
    TimeEntry? latest;
    for (final DayEntry(:entry) in entries) {
      if (entry.start.isAfter(running.start)) break;
      if (latest == null || entry.end!.isAfter(latest.end!)) latest = entry;
    }
    if (latest == null ||
        running.start.difference(latest.end!) <= _longestNonBreak) {
      return null;
    }
    return Break(
      start: latest.end!,
      end: running.start,
      previousEntryId: latest.id,
      nextEntryId: running.id,
    );
  }

  static const _longestNonBreak = Duration(minutes: 1);

  /// Breaks and overlaps are measured against the latest end of all earlier
  /// entries, so that an entry inside a longer one leaves no phantom break.
  static List<DayItem> _withBreaksAndOverlaps(List<DayEntry> entries) {
    final items = <DayItem>[];
    DayEntry? latest;
    for (final item in entries) {
      final entry = item.entry;
      final latestEnd = latest?.entry.end;
      Overlap? overlap;
      if (latest != null && latestEnd != null) {
        if (entry.start.difference(latestEnd) > _longestNonBreak) {
          items.add(
            Break(
              start: latestEnd,
              end: entry.start,
              previousEntryId: latest.entry.id,
              nextEntryId: entry.id,
            ),
          );
        } else if (entry.start.isBefore(latestEnd)) {
          final overlapEnd = entry.end!.isBefore(latestEnd)
              ? entry.end!
              : latestEnd;
          overlap = Overlap(
            length: overlapEnd.difference(entry.start),
            project: latest.project,
          );
        }
      }
      items.add(overlap == null ? item : item.withOverlap(overlap));
      if (latestEnd == null || entry.end!.isAfter(latestEnd)) latest = item;
    }
    return List.unmodifiable(items);
  }
}

/// Something shown in a day of the timeline: an entry or a break.
sealed class DayItem {
  const DayItem();
}

/// A completed time entry together with its project and the warnings that
/// apply to it.
final class DayEntry extends DayItem {
  const DayEntry({
    required this.entry,
    required this.project,
    required this.groupColor,
    this.overlap,
  });

  final TimeEntry entry;
  final Project project;

  /// The color of the project's group as an opaque ARGB integer, or null
  /// for a project without a group.
  final int? groupColor;

  /// Set when the entry starts before the latest end of the earlier entries
  /// of its day; the day derives it.
  final Overlap? overlap;

  /// Whether the entry ends on a later local day than it starts. An end at
  /// exactly midnight still belongs to the start day.
  bool get endsOnLaterDay {
    final start = entry.start;
    final nextMidnight = DateTime(start.year, start.month, start.day + 1);
    return entry.end!.isAfter(nextMidnight);
  }

  DayEntry withOverlap(Overlap overlap) => DayEntry(
    entry: entry,
    project: project,
    groupColor: groupColor,
    overlap: overlap,
  );
}

/// The minutes an entry shares with the earlier entries of its day.
final class Overlap {
  const Overlap({required this.length, required this.project});

  /// How long the entry starts before the latest end, at most its own length.
  final Duration length;

  /// The project of the entry holding that latest end.
  final Project project;
}

/// Untracked time between two entries of the same day. Never stored.
final class Break extends DayItem {
  const Break({
    required this.start,
    required this.end,
    required this.previousEntryId,
    required this.nextEntryId,
  });

  /// The latest end of the entries before the break.
  final DateTime start;

  /// The start of the entry after the break.
  final DateTime end;

  /// The entry holding the latest end before the break.
  final int previousEntryId;

  /// The entry right after the break.
  final int nextEntryId;

  Duration get length => end.difference(start);
}
