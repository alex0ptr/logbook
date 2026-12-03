import 'dart:io';
import 'dart:math';

import 'package:toml/toml.dart';

/// The configuration of the app, read from `config.toml`.
final class AppConfig {
  const AppConfig({
    required this.databasePath,
    required this.apiEnabled,
    required this.apiPort,
    required this.apiToken,
    required this.logLevel,
  });

  /// The SQLite file, absolute.
  final String databasePath;
  final bool apiEnabled;
  final int apiPort;

  /// What clients send as bearer token; null only while the API is off.
  final String? apiToken;

  /// `debug`, `info`, `warn` or `error`.
  final String logLevel;
}

/// The configuration file is invalid. The app does not start, and the file
/// is left as it is.
final class ConfigException implements Exception {
  const ConfigException(this.message, {this.line});

  /// What is wrong, in English.
  final String message;

  /// The 1-based line the problem is on, if it belongs to one.
  final int? line;

  @override
  String toString() =>
      'config.toml${line == null ? '' : ', line $line'}: $message';
}

const configFileName = 'config.toml';

/// The environment variable that sets the API port of a configuration that is
/// created, so that a development run does not take the port of the installed
/// app. It does not change a file that exists.
const apiPortVariable = 'LOGBOOK_API_PORT';
const _defaultPort = 48213;
const _logLevels = ['debug', 'info', 'warn', 'error'];

/// Reads `config.toml` in [dir]. On the first start, when there is none, it
/// creates [dir] and the file with defaults and a generated token, readable
/// by its owner only. An existing file is never written to.
///
/// Throws a [ConfigException] if the file is invalid.
AppConfig loadConfig(
  Directory dir, {
  Random? random,
  Map<String, String> environment = const {},
}) {
  final file = File('${dir.path}/$configFileName');
  if (!file.existsSync()) {
    // Checked before anything is written, so a bad value leaves no file.
    final port = _portFrom(environment);
    dir.createSync(recursive: true);
    // The token is a secret, so the file is locked down before it is filled.
    file.createSync();
    final chmod = Process.runSync('chmod', ['600', file.path]);
    if (chmod.exitCode != 0) {
      throw FileSystemException(
        'Could not restrict the permissions of the configuration file',
        file.path,
      );
    }
    file.writeAsStringSync(
      defaultConfigText(
        databasePath: '${dir.path}/logbook.sqlite',
        token: _generateToken(random ?? Random.secure()),
        port: port,
      ),
    );
  }
  return parseConfig(file.readAsStringSync(), directory: dir.path);
}

/// The text of a freshly created `config.toml`.
String defaultConfigText({
  required String databasePath,
  required String token,
  int port = _defaultPort,
}) =>
    '''
# Logbook configuration. Changes apply when the app is restarted.
# Logbook never rewrites this file.

[database]
# The SQLite file. A relative path is relative to this folder.
path = ${_toml(databasePath)}

[api]
# The local JSON-RPC and MCP API. It listens on 127.0.0.1 only.
enabled = true
port = $port
# Clients send this as "Authorization: Bearer <token>".
token = ${_toml(token)}

[log]
# One of: debug, info, warn, error.
level = "info"
''';

/// [value] as TOML text, escaped by the TOML package.
String _toml(String value) => TomlValue.from(value).toString();

/// The port [apiPortVariable] names in [environment], or the default.
int _portFrom(Map<String, String> environment) {
  final text = environment[apiPortVariable]?.trim();
  if (text == null || text.isEmpty) return _defaultPort;
  final port = int.tryParse(text);
  if (port == null || port < 1 || port > 65535) {
    throw ConfigException(
      '$apiPortVariable must be a whole number between 1 and 65535, '
      'not "$text".',
    );
  }
  return port;
}

String _generateToken(Random random) => [
  for (var i = 0; i < 32; i++)
    random.nextInt(256).toRadixString(16).padLeft(2, '0'),
].join();

/// The tables of `config.toml` and the keys each of them may have.
const _knownKeys = {
  'database': {'path'},
  'api': {'enabled', 'port', 'token'},
  'log': {'level'},
};

/// Parses the text of a `config.toml`; [directory] is what a relative
/// database path is relative to.
///
/// The text is read by the `toml` package, so any valid TOML layout works,
/// e.g. `[api]` tables as well as `api = { ... }`. What this adds is the
/// meaning of the three tables `database`, `api` and `log` and the line of
/// whatever is wrong.
AppConfig parseConfig(String text, {required String directory}) {
  final Map<String, Object?> document;
  try {
    document = TomlDocument.parse(text).toMap();
  } on TomlException catch (e) {
    throw _syntaxError(text, e);
  }
  for (final MapEntry(:key, :value) in document.entries) {
    if (value is! Map) {
      throw ConfigException(
        'A key belongs in a table such as [api].',
        line: _lineOf(text, [key]),
      );
    }
    final known = _knownKeys[key];
    if (known == null) {
      throw ConfigException(
        'Unknown table "$key".',
        line: _lineOf(text, [key]),
      );
    }
    for (final name in value.keys.cast<String>()) {
      if (!known.contains(name)) {
        throw ConfigException(
          'Unknown key "$name" in [$key].',
          line: _lineOf(text, [key, name]),
        );
      }
    }
  }

  /// The value at `table.key`, which must be a [T], or [fallback].
  T typed<T>(String table, String key, T fallback, String expected) {
    final value = (document[table] as Map?)?[key];
    if (value == null) return fallback;
    if (value is! T) {
      throw ConfigException(expected, line: _lineOf(text, [table, key]));
    }
    return value;
  }

  final path = typed<String>(
    'database',
    'path',
    '$directory/logbook.sqlite',
    'The database path must be a string.',
  );
  if (path.trim().isEmpty) {
    throw ConfigException(
      'The database path must not be empty.',
      line: _lineOf(text, ['database', 'path']),
    );
  }
  final enabled = typed<bool>(
    'api',
    'enabled',
    true,
    'api.enabled must be true or false.',
  );
  final port = typed<int>(
    'api',
    'port',
    _defaultPort,
    'api.port must be a whole number.',
  );
  if (port < 1 || port > 65535) {
    throw ConfigException(
      'api.port must be between 1 and 65535.',
      line: _lineOf(text, ['api', 'port']),
    );
  }
  final token = typed<String?>(
    'api',
    'token',
    null,
    'The API token must be a string.',
  );
  if (enabled && (token == null || token.isEmpty)) {
    throw const ConfigException(
      'api.token must be set while the API is enabled.',
    );
  }
  final level = typed<String>(
    'log',
    'level',
    'info',
    'The log level must be a string.',
  );
  if (!_logLevels.contains(level)) {
    throw ConfigException(
      'The log level must be one of ${_logLevels.join(', ')}.',
      line: _lineOf(text, ['log', 'level']),
    );
  }
  return AppConfig(
    databasePath: _isAbsolute(path) ? path : '$directory/$path',
    apiEnabled: enabled,
    apiPort: port,
    apiToken: token,
    logLevel: level,
  );
}

bool _isAbsolute(String path) =>
    path.startsWith('/') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path);

/// The error for [text] that the TOML package refused with [error].
///
/// The package reports where parsing stopped, which for a bad line is the
/// end of the line before it. The bad line itself is the first one that
/// the package cannot parse together with those before it.
ConfigException _syntaxError(String text, TomlException error) {
  final lines = text.split('\n');
  for (var count = 1; count <= lines.length; count++) {
    try {
      // Building the map is what finds a key or table defined twice.
      TomlDocument.parse(lines.take(count).join('\n')).toMap();
    } on TomlException catch (e) {
      final message = e is TomlParserException
          ? 'This line is not valid TOML (${e.message}).'
          : e.message;
      return ConfigException(message, line: count);
    }
  }
  return ConfigException(error.message);
}

/// The first line from which the document has a value at [path]; null if
/// the lines cannot be told apart, e.g. inside a multi-line value.
int? _lineOf(String text, List<String> path) {
  final lines = text.split('\n');
  for (var count = 1; count <= lines.length; count++) {
    final Map<String, Object?> document;
    try {
      document = TomlDocument.parse(lines.take(count).join('\n')).toMap();
    } on TomlException {
      continue;
    }
    Object? node = document;
    for (final name in path) {
      node = node is Map ? node[name] : null;
    }
    if (node != null || _hasPath(document, path)) return count;
  }
  return null;
}

bool _hasPath(Map<String, Object?> document, List<String> path) {
  Object? node = document;
  for (final name in path) {
    if (node is! Map || !node.containsKey(name)) return false;
    node = node[name];
  }
  return true;
}
