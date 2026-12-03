import 'dart:convert';
import 'dart:io';

import 'package:logbook_core/logbook_core.dart';
import 'package:logging/logging.dart' as logging;

/// The level called [name] in the configuration file: `debug`, `info`,
/// `warn` or `error`.
logging.Level parseLogLevel(String name) =>
    _levels[name] ??
    (throw ArgumentError.value(name, 'name', 'Unknown log level'));

const _levels = {
  'debug': logging.Level.FINE,
  'info': logging.Level.INFO,
  'warn': logging.Level.WARNING,
  'error': logging.Level.SEVERE,
};

/// Where finished log lines go.
abstract interface class LogSink {
  /// Writes one [line], which has no line break, and tells whether it had
  /// to start a new file for it.
  bool write(String line);
}

/// Writes events as logfmt, one line each: `time`, `level`, `event` and the
/// given fields. Levels, filtering and the time of each event come from
/// `package:logging`; this adds the logfmt lines.
///
/// Fields are for identifiers, counts and outcomes. Free text typed by the
/// user, such as a note or a description, does not belong in them.
final class Logger implements LogbookLog {
  Logger({required logging.Level level, required this.sink})
    : _logger = logging.Logger.detached('logbook')..level = level {
    _logger.onRecord.listen(_write);
  }

  final LogSink sink;
  final logging.Logger _logger;

  @override
  void debug(String event, [Map<String, Object> fields = const {}]) =>
      _log(logging.Level.FINE, event, fields);

  @override
  void info(String event, [Map<String, Object> fields = const {}]) =>
      _log(logging.Level.INFO, event, fields);

  @override
  void warn(String event, [Map<String, Object> fields = const {}]) =>
      _log(logging.Level.WARNING, event, fields);

  @override
  void error(String event, [Map<String, Object> fields = const {}]) =>
      _log(logging.Level.SEVERE, event, fields);

  void _log(logging.Level at, String event, Map<String, Object> fields) {
    // Checked here, because an error inside the record listener would not
    // reach the caller.
    fields.keys.forEach(_key);
    _logger.log(at, (name: event, fields: fields));
  }

  void _write(logging.LogRecord record) {
    final _Event(:name, :fields) = record.object! as _Event;
    if (sink.write(_line(record.time, record.level, name, fields))) {
      // Written directly: logging from inside the listener is not allowed.
      sink.write(_line(record.time, logging.Level.INFO, 'log_rotated'));
    }
  }

  static String _line(
    DateTime time,
    logging.Level level,
    String event, [
    Map<String, Object> fields = const {},
  ]) {
    final utc = time.toUtc().toIso8601String().replaceFirst(
      RegExp(r'\.\d+Z$'),
      'Z',
    );
    return [
      'time=$utc',
      'level=${_names[level]}',
      'event=${_value(event)}',
      for (final MapEntry(:key, :value) in fields.entries)
        '$key=${_value('$value')}',
    ].join(' ');
  }

  static final _names = {for (final e in _levels.entries) e.value: e.key};

  static final _plainKey = RegExp(r'^[A-Za-z_][\w.-]*$');

  static void _key(String key) {
    if (!_plainKey.hasMatch(key)) {
      throw ArgumentError.value(key, 'key', 'Not a plain logfmt key');
    }
  }

  /// [value] bare if it is plain, otherwise quoted with escapes.
  static String _value(String value) {
    if (value.isNotEmpty && !RegExp(r'[\s"=\\]').hasMatch(value)) return value;
    final escaped = value
        .replaceAll(r'\', r'\\')
        .replaceAll('"', r'\"')
        .replaceAll('\n', r'\n')
        .replaceAll('\r', r'\r')
        .replaceAll('\t', r'\t');
    return '"$escaped"';
  }
}

/// What a [Logger] hands to `package:logging` as the message of a record.
typedef _Event = ({String name, Map<String, Object> fields});

/// Appends lines to `logbook.log` in a folder and rotates it by size: when
/// a line would push the file past [maxBytes], the file becomes `.1`, an
/// earlier `.1` becomes `.2` and so on, and only [keep] old files are kept.
final class RotatingFileSink implements LogSink {
  RotatingFileSink(
    Directory dir, {
    this.maxBytes = defaultMaxBytes,
    this.keep = defaultKeep,
    String name = 'logbook.log',
  }) : _path = '${dir.path}/$name' {
    dir.createSync(recursive: true);
    final file = File(_path);
    _size = file.existsSync() ? file.lengthSync() : 0;
  }

  static const defaultMaxBytes = 5 * 1024 * 1024;
  static const defaultKeep = 3;

  final int maxBytes;
  final int keep;
  final String _path;
  late int _size;

  @override
  bool write(String line) {
    final bytes = utf8.encode('$line\n').length;
    final rotate = _size > 0 && _size + bytes > maxBytes;
    if (rotate) _rotate();
    File(_path).writeAsStringSync('$line\n', mode: FileMode.append);
    _size += bytes;
    return rotate;
  }

  void _rotate() {
    final oldest = File('$_path.$keep');
    if (oldest.existsSync()) oldest.deleteSync();
    for (var i = keep - 1; i >= 1; i--) {
      final file = File('$_path.$i');
      if (file.existsSync()) file.renameSync('$_path.${i + 1}');
    }
    File(_path).renameSync('$_path.1');
    _size = 0;
  }
}
