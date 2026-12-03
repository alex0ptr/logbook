import 'domain.dart';

/// The source of all time. Nothing in Logbook reads the system clock directly.
abstract interface class Clock {
  DateTime now();
}

/// Reads the system clock.
final class SystemClock implements Clock {
  const SystemClock();

  @override
  DateTime now() => DateTime.now();
}

/// Persistence for projects and time entries.
///
/// Times passed in are whole minutes; implementations store them as Unix
/// seconds and return them as local [DateTime]s.
abstract interface class LogbookStore {
  /// All projects, archived ones too, in creation order.
  List<Project> listProjects();

  Project? findProject(int id);

  Project insertProject(
    String name, {
    String? description,
    Duration? estimate,
    int color = defaultProjectColor,
  });

  /// Replaces the stored project with the same ID.
  void updateProject(Project project);

  /// The keys of the top-level blocks of the project list in their manual
  /// order, as [ProjectBlock.key] gives them.
  List<String> listBlockOrder();

  void saveBlockOrder(List<String> keys);

  /// The color of each group, by group name.
  Map<String, int> listGroupColors();

  void saveGroupColor(String group, int color);

  /// The entry with [id], running or completed.
  TimeEntry? findEntry(int id);

  /// The entry without an end, if any. At most one exists.
  TimeEntry? findRunningEntry();

  /// All completed entries, ordered by start, then by ID.
  List<TimeEntry> listCompletedEntries();

  /// The completed entries starting at or after [from] and before [to],
  /// ordered by start, then by ID.
  List<TimeEntry> listCompletedEntriesStarting({
    required DateTime from,
    required DateTime to,
  });

  /// The summed duration of the completed entries of the project with
  /// [projectId], overlaps counted twice. The running entry is not included.
  Duration completedDurationOf(int projectId);

  TimeEntry insertEntry({
    required int projectId,
    required DateTime start,
    DateTime? end,
    String? note,
    List<String> externalIds = const [],
  });

  /// Replaces the stored entry with the same ID.
  void updateEntry(TimeEntry entry);

  void deleteEntry(int id);

  /// Runs [action] atomically: if it throws, none of its writes are kept.
  T transaction<T>(T Function() action);
}

/// Where Logbook says what it is doing, one event per call: [event] names
/// what happens in plain words, [fields] carry IDs, counts, durations and
/// outcomes.
///
/// Free text the user wrote, such as notes, descriptions and project names,
/// never goes into a log, and neither does anything secret.
abstract interface class LogbookLog {
  /// Detail that helps while developing.
  void debug(String event, [Map<String, Object> fields = const {}]);

  /// What happened to the data.
  void info(String event, [Map<String, Object> fields = const {}]);

  /// Something that was refused or recovered from.
  void warn(String event, [Map<String, Object> fields = const {}]);

  /// Something that failed.
  void error(String event, [Map<String, Object> fields = const {}]);
}

/// A [LogbookLog] that drops everything.
final class NoLog implements LogbookLog {
  const NoLog();

  @override
  void debug(String event, [Map<String, Object> fields = const {}]) {}

  @override
  void info(String event, [Map<String, Object> fields = const {}]) {}

  @override
  void warn(String event, [Map<String, Object> fields = const {}]) {}

  @override
  void error(String event, [Map<String, Object> fields = const {}]) {}
}
