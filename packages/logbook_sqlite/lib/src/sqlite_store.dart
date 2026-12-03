import 'dart:convert';
import 'dart:io';

import 'package:logbook_core/logbook_core.dart';
import 'package:sqlite3/sqlite3.dart';

import 'migrations.dart';
import 'transaction.dart';

/// The [LogbookStore] on a SQLite database.
///
/// Times are stored as Unix seconds.
final class SqliteStore implements LogbookStore {
  SqliteStore._(this._db, this._log) {
    // Foreign keys keep entries from pointing at a missing project, and the
    // write-ahead log lets the screen read while the API writes.
    _db.execute('PRAGMA foreign_keys = ON');
    _db.execute('PRAGMA journal_mode = WAL');
    _log.debug('database_configured', {
      'journal_mode': 'wal',
      'foreign_keys': true,
    });
    migrate(_db, log: _log);
  }

  /// Opens the database file at [path], creating it and its folders if
  /// needed, and brings its schema up to date. Each schema step is logged
  /// to [log], and so is anything that goes wrong on the way.
  factory SqliteStore.open(String path, {LogbookLog log = const NoLog()}) {
    File(path).parent.createSync(recursive: true);
    return SqliteStore._(sqlite3.open(path), log);
  }

  /// A fresh database that lives only in memory, for tests.
  factory SqliteStore.inMemory({LogbookLog log = const NoLog()}) =>
      SqliteStore._(sqlite3.openInMemory(), log);

  final Database _db;
  final LogbookLog _log;

  /// The version of the schema in the database.
  int get schemaVersion => _db.userVersion;

  void close() {
    _db.close();
    _log.debug('database_closed');
  }

  @override
  List<Project> listProjects() => [
    for (final row in _db.select('$_selectProjects ORDER BY id')) _project(row),
  ];

  @override
  Project? findProject(int id) {
    final rows = _db.select('$_selectProjects WHERE id = ?', [id]);
    return rows.isEmpty ? null : _project(rows.single);
  }

  @override
  Project insertProject(
    String name, {
    String? description,
    Duration? estimate,
    int color = defaultProjectColor,
  }) {
    _db.execute(
      'INSERT INTO projects (name, description, estimate_seconds, color) '
      'VALUES (?, ?, ?, ?)',
      [name, description, estimate?.inSeconds, color],
    );
    return findProject(_db.lastInsertRowId)!;
  }

  @override
  void updateProject(Project project) {
    _db.execute(
      'UPDATE projects SET name = ?, description = ?, estimate_seconds = ?, '
      'archived = ?, color = ? WHERE id = ?',
      [
        project.name,
        project.description,
        project.estimate?.inSeconds,
        project.archived ? 1 : 0,
        project.color,
        project.id,
      ],
    );
    if (_db.updatedRows != 1) throw StateError('Unknown project ${project.id}');
  }

  @override
  List<String> listBlockOrder() => [
    for (final row in _db.select(
      'SELECT key FROM block_order ORDER BY position',
    ))
      row['key'] as String,
  ];

  @override
  void saveBlockOrder(List<String> keys) {
    // The order is replaced as a whole, so no half-written order survives.
    _db.execute('DELETE FROM block_order');
    for (final key in keys) {
      _db.execute('INSERT INTO block_order (key) VALUES (?)', [key]);
    }
    _log.debug('block_order_saved', {'count': keys.length});
  }

  @override
  Map<String, int> listGroupColors() => {
    for (final row in _db.select('SELECT name, color FROM group_colors'))
      row['name'] as String: row['color'] as int,
  };

  @override
  void saveGroupColor(String group, int color) => _db.execute(
    'INSERT INTO group_colors (name, color) VALUES (?, ?) '
    'ON CONFLICT (name) DO UPDATE SET color = excluded.color',
    [group, color],
  );

  @override
  TimeEntry? findEntry(int id) {
    final rows = _db.select('$_selectEntries WHERE id = ?', [id]);
    return rows.isEmpty ? null : _entry(rows.single);
  }

  @override
  TimeEntry? findRunningEntry() {
    final rows = _db.select('$_selectEntries WHERE end_at IS NULL');
    return rows.isEmpty ? null : _entry(rows.single);
  }

  @override
  List<TimeEntry> listCompletedEntries() => [
    for (final row in _db.select(
      '$_selectEntries WHERE end_at IS NOT NULL ORDER BY start_at, id',
    ))
      _entry(row),
  ];

  @override
  List<TimeEntry> listCompletedEntriesStarting({
    required DateTime from,
    required DateTime to,
  }) => [
    for (final row in _db.select(
      '$_selectEntries WHERE end_at IS NOT NULL '
      'AND start_at >= ? AND start_at < ? ORDER BY start_at, id',
      [_seconds(from), _seconds(to)],
    ))
      _entry(row),
  ];

  @override
  Duration completedDurationOf(int projectId) {
    final row = _db.select(
      'SELECT COALESCE(SUM(end_at - start_at), 0) AS seconds '
      'FROM time_entries WHERE project_id = ? AND end_at IS NOT NULL',
      [projectId],
    ).single;
    return Duration(seconds: row['seconds'] as int);
  }

  @override
  TimeEntry insertEntry({
    required int projectId,
    required DateTime start,
    DateTime? end,
    String? note,
    List<String> externalIds = const [],
  }) {
    _db.execute(
      'INSERT INTO time_entries '
      '(project_id, start_at, end_at, note, external_ids) '
      'VALUES (?, ?, ?, ?, ?)',
      [
        projectId,
        _seconds(start),
        _secondsOrNull(end),
        note,
        jsonEncode(externalIds),
      ],
    );
    return TimeEntry(
      id: _db.lastInsertRowId,
      projectId: projectId,
      start: _time(_seconds(start)),
      end: _timeOrNull(_secondsOrNull(end)),
      note: note,
      externalIds: List.unmodifiable(externalIds),
    );
  }

  @override
  void updateEntry(TimeEntry entry) {
    _db.execute(
      'UPDATE time_entries SET project_id = ?, start_at = ?, end_at = ?, '
      'note = ?, external_ids = ? '
      'WHERE id = ?',
      [
        entry.projectId,
        _seconds(entry.start),
        _secondsOrNull(entry.end),
        entry.note,
        jsonEncode(entry.externalIds),
        entry.id,
      ],
    );
    if (_db.updatedRows != 1) throw StateError('Unknown entry ${entry.id}');
  }

  @override
  void deleteEntry(int id) =>
      _db.execute('DELETE FROM time_entries WHERE id = ?', [id]);

  @override
  T transaction<T>(T Function() action) =>
      inTransaction(_db, action, log: _log);

  static const _selectEntries =
      'SELECT id, project_id, start_at, end_at, note, external_ids '
      'FROM time_entries';

  static const _selectProjects =
      'SELECT id, name, description, estimate_seconds, archived, color '
      'FROM projects';

  static Project _project(Row row) => Project(
    id: row['id'] as int,
    name: row['name'] as String,
    description: row['description'] as String?,
    estimate: switch (row['estimate_seconds'] as int?) {
      final seconds? => Duration(seconds: seconds),
      null => null,
    },
    archived: (row['archived'] as int) != 0,
    color: row['color'] as int,
  );

  static TimeEntry _entry(Row row) => TimeEntry(
    id: row['id'] as int,
    projectId: row['project_id'] as int,
    start: _time(row['start_at'] as int),
    end: _timeOrNull(row['end_at'] as int?),
    note: row['note'] as String?,
    externalIds: List.unmodifiable(
      (jsonDecode(row['external_ids'] as String) as List<Object?>)
          .cast<String>(),
    ),
  );

  static int _seconds(DateTime time) => time.millisecondsSinceEpoch ~/ 1000;

  static int? _secondsOrNull(DateTime? time) =>
      time == null ? null : _seconds(time);

  static DateTime? _timeOrNull(int? seconds) =>
      seconds == null ? null : _time(seconds);

  static DateTime _time(int seconds) =>
      DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
}
