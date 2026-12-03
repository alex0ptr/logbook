import 'domain.dart';
import 'ports.dart';

/// A clock that only moves when told to.
final class FakeClock implements Clock {
  FakeClock(this._now);

  DateTime _now;

  @override
  DateTime now() => _now;

  void set(DateTime now) => _now = now;

  void advance(Duration duration) => _now = _now.add(duration);
}

/// A [LogbookStore] held in memory, for tests.
final class InMemoryStore implements LogbookStore {
  var _projects = <Project>[];
  var _entries = <TimeEntry>[];
  var _blockOrder = <String>[];
  var _groupColors = <String, int>{};
  var _nextProjectId = 1;
  var _nextEntryId = 1;

  @override
  List<Project> listProjects() => List.unmodifiable(_projects);

  @override
  Project? findProject(int id) {
    for (final project in _projects) {
      if (project.id == id) return project;
    }
    return null;
  }

  @override
  Project insertProject(
    String name, {
    String? description,
    Duration? estimate,
    int color = defaultProjectColor,
  }) {
    final project = Project(
      id: _nextProjectId++,
      name: name,
      description: description,
      estimate: _wholeSeconds(estimate),
      color: color,
    );
    _projects.add(project);
    return project;
  }

  @override
  void updateProject(Project project) {
    final index = _projects.indexWhere((p) => p.id == project.id);
    if (index < 0) throw StateError('Unknown project ${project.id}');
    _projects[index] = Project(
      id: project.id,
      name: project.name,
      description: project.description,
      estimate: _wholeSeconds(project.estimate),
      archived: project.archived,
      color: project.color,
    );
  }

  @override
  List<String> listBlockOrder() => List.unmodifiable(_blockOrder);

  @override
  void saveBlockOrder(List<String> keys) => _blockOrder = List.of(keys);

  @override
  Map<String, int> listGroupColors() => Map.unmodifiable(_groupColors);

  @override
  void saveGroupColor(String group, int color) => _groupColors[group] = color;

  /// Mirrors a real store, which keeps an estimate in whole seconds.
  static Duration? _wholeSeconds(Duration? duration) =>
      duration == null ? null : Duration(seconds: duration.inSeconds);

  @override
  TimeEntry? findEntry(int id) {
    for (final entry in _entries) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  @override
  TimeEntry? findRunningEntry() {
    for (final entry in _entries) {
      if (entry.isRunning) return entry;
    }
    return null;
  }

  @override
  List<TimeEntry> listCompletedEntries() {
    final completed = _entries.where((e) => !e.isRunning).toList()
      ..sort((a, b) {
        final byStart = a.start.compareTo(b.start);
        return byStart != 0 ? byStart : a.id.compareTo(b.id);
      });
    return List.unmodifiable(completed);
  }

  @override
  List<TimeEntry> listCompletedEntriesStarting({
    required DateTime from,
    required DateTime to,
  }) => List.unmodifiable(
    listCompletedEntries().where(
      (e) => !e.start.isBefore(from) && e.start.isBefore(to),
    ),
  );

  @override
  Duration completedDurationOf(int projectId) => _entries
      .where((e) => e.projectId == projectId && !e.isRunning)
      .fold(Duration.zero, (sum, e) => sum + e.duration);

  @override
  TimeEntry insertEntry({
    required int projectId,
    required DateTime start,
    DateTime? end,
    String? note,
    List<String> externalIds = const [],
  }) {
    if (findProject(projectId) == null) {
      throw StateError('Unknown project $projectId');
    }
    if (end == null && findRunningEntry() != null) {
      throw StateError('Another entry is already running');
    }
    final entry = _asStored(
      TimeEntry(
        id: _nextEntryId++,
        projectId: projectId,
        start: start,
        end: end,
        note: note,
        externalIds: externalIds,
      ),
    );
    _entries.add(entry);
    return entry;
  }

  @override
  void updateEntry(TimeEntry entry) {
    final index = _entries.indexWhere((e) => e.id == entry.id);
    if (index < 0) throw StateError('Unknown entry ${entry.id}');
    _entries[index] = _asStored(entry);
  }

  @override
  void deleteEntry(int id) => _entries.removeWhere((e) => e.id == id);

  @override
  T transaction<T>(T Function() action) {
    final projects = List.of(_projects);
    final entries = List.of(_entries);
    final blockOrder = List.of(_blockOrder);
    final groupColors = Map.of(_groupColors);
    final nextProjectId = _nextProjectId;
    final nextEntryId = _nextEntryId;
    try {
      return action();
    } catch (_) {
      _projects = projects;
      _entries = entries;
      _blockOrder = blockOrder;
      _groupColors = groupColors;
      _nextProjectId = nextProjectId;
      _nextEntryId = nextEntryId;
      rethrow;
    }
  }

  /// Mirrors a real store, which keeps whole seconds and returns local time.
  static TimeEntry _asStored(TimeEntry entry) => TimeEntry(
    id: entry.id,
    projectId: entry.projectId,
    start: _local(entry.start),
    end: switch (entry.end) {
      final end? => _local(end),
      null => null,
    },
    note: entry.note,
    externalIds: List.unmodifiable(entry.externalIds),
  );

  static DateTime _local(DateTime time) => DateTime.fromMillisecondsSinceEpoch(
    time.millisecondsSinceEpoch ~/ 1000 * 1000,
  );
}

/// One event a [RecordingLog] heard.
final class LogEntry {
  const LogEntry(this.level, this.event, this.fields);

  /// `debug`, `info`, `warn` or `error`.
  final String level;
  final String event;
  final Map<String, Object> fields;

  @override
  String toString() => '$level $event $fields';
}

/// A [LogbookLog] that keeps what it hears, for tests.
final class RecordingLog implements LogbookLog {
  final entries = <LogEntry>[];

  /// The events called [event], in the order they happened.
  List<LogEntry> named(String event) => [
    for (final entry in entries)
      if (entry.event == event) entry,
  ];

  /// Everything heard, one event per line.
  String get text => entries.join('\n');

  void clear() => entries.clear();

  @override
  void debug(String event, [Map<String, Object> fields = const {}]) =>
      entries.add(LogEntry('debug', event, {...fields}));

  @override
  void info(String event, [Map<String, Object> fields = const {}]) =>
      entries.add(LogEntry('info', event, {...fields}));

  @override
  void warn(String event, [Map<String, Object> fields = const {}]) =>
      entries.add(LogEntry('warn', event, {...fields}));

  @override
  void error(String event, [Map<String, Object> fields = const {}]) =>
      entries.add(LogEntry('error', event, {...fields}));
}
