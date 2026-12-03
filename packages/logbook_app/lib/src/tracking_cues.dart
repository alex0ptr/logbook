import 'package:logbook_core/logbook_core.dart';

import 'sounds.dart';

/// Tells what each change of the logbook did to tracking, as the [Cue] to
/// mark it with: a fresh start, a switch to another entry, or a stop.
///
/// It compares what runs now with what ran at the last change, so it hears
/// every way tracking changes: a click, a hotkey or an agent through the
/// API. What runs when it is made is where it starts from, so making it is
/// silent.
final class TrackingCues {
  TrackingCues(this._logbook, {this._log = const NoLog()})
    : _running = _logbook.status()?.entry;

  /// A start is a fresh start, not a switch, when no entry ended within
  /// this long before it.
  static const freshStartGap = Duration(minutes: 20);

  final Logbook _logbook;
  final LogbookLog _log;

  /// The entry that ran at the last change.
  TimeEntry? _running;

  /// The cue for what changed since the last call; null when tracking did
  /// not change, e.g. when only the note of the running entry did.
  Cue? next() {
    final before = _running;
    final now = _logbook.status()?.entry;
    _running = now;
    final cue = switch ((before, now)) {
      (null, final started?) =>
        _isFreshStart(started) ? Cue.start : Cue.switchEntry,
      // An entry dropped for being zero minutes long can hand its ID on to
      // the next one, so a switch within a minute keeps the ID but not the
      // project. Starting the same project again never makes a new entry.
      (final ran?, final runs?)
          when ran.id != runs.id || ran.projectId != runs.projectId =>
        Cue.switchEntry,
      (_?, null) => Cue.stop,
      _ => null,
    };
    if (cue != null) {
      _log.debug('tracking_cue', {
        'cue': cue.name,
        'from_entry': ?before?.id,
        'to_entry': ?now?.id,
      });
    }
    return cue;
  }

  /// Whether no entry ended within [freshStartGap] before [started]. Only
  /// entries that ended by then count, not those planned for later.
  bool _isFreshStart(TimeEntry started) {
    DateTime? lastEnd;
    for (final entry in _logbook.listEntries()) {
      final end = entry.end!;
      if (end.isAfter(started.start)) continue;
      if (lastEnd == null || end.isAfter(lastEnd)) lastEnd = end;
    }
    final fresh =
        lastEnd == null || started.start.difference(lastEnd) >= freshStartGap;
    _log.debug('start_judged', {
      'entry': started.id,
      'fresh': fresh,
      'minutes_since_last': ?lastEnd == null
          ? null
          : started.start.difference(lastEnd).inMinutes,
    });
    return fresh;
  }
}
