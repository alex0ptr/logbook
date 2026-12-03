import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:logbook_app/src/config.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('logbook_config'));
  tearDown(() => dir.deleteSync(recursive: true));

  File configFile() => File('${dir.path}/config.toml');

  const valid = '''
# Logbook configuration

[database]
path = "/data/logbook.sqlite"

[api]
enabled = false
port = 9001
token = "secret"

[log]
level = "debug"
''';

  group('first start', () {
    test('creates config.toml with defaults and a generated token', () {
      final config = loadConfig(dir, random: Random(1));

      expect(configFile().existsSync(), isTrue);
      expect(config.databasePath, '${dir.path}/logbook.sqlite');
      expect(config.apiEnabled, isTrue);
      expect(config.apiPort, 48213);
      expect(config.logLevel, 'info');
      expect(config.apiToken, matches(RegExp(r'^[0-9a-f]{64}$')));
    });

    test('the created file reads back as the same configuration', () {
      final created = loadConfig(dir, random: Random(1));

      final again = loadConfig(dir);

      expect(again.databasePath, created.databasePath);
      expect(again.apiToken, created.apiToken);
      expect(again.apiPort, created.apiPort);
    });

    test('the file is readable by its owner only', () {
      loadConfig(dir);

      expect(configFile().statSync().mode & 0x1FF, 0x180); // 0600
    });

    test('every first start gets a different token', () {
      final other = Directory.systemTemp.createTempSync('logbook_config');
      addTearDown(() => other.deleteSync(recursive: true));

      expect(loadConfig(dir).apiToken, isNot(loadConfig(other).apiToken));
    });

    test('writes a path with quotes and backslashes so it reads back', () {
      final odd = Directory('${dir.path}/we"ird\\folder \'x\'');

      final config = loadConfig(odd);

      expect(config.databasePath, '${odd.path}/logbook.sqlite');
    });

    test('creates the folder if it is missing', () {
      final nested = Directory('${dir.path}/a/b');

      loadConfig(nested);

      expect(File('${nested.path}/config.toml').existsSync(), isTrue);
    });
  });

  group('the port of a new configuration', () {
    test('is 48213 by default', () {
      expect(loadConfig(dir).apiPort, 48213);
      expect(configFile().readAsStringSync(), contains('port = 48213'));
    });

    test('is the one LOGBOOK_API_PORT names, so a development run can have its own', () {
      final config = loadConfig(
        dir,
        environment: {'LOGBOOK_API_PORT': '48214'},
      );

      expect(config.apiPort, 48214);
      expect(configFile().readAsStringSync(), contains('port = 48214'));
    });

    test('ignores an empty variable', () {
      expect(
        loadConfig(dir, environment: {'LOGBOOK_API_PORT': '  '}).apiPort,
        48213,
      );
    });

    test('is not touched by the variable once the file exists', () {
      configFile().writeAsStringSync('[api]\nport = 9001\ntoken = "t"\n');

      final config = loadConfig(
        dir,
        environment: {'LOGBOOK_API_PORT': '48214'},
      );

      expect(config.apiPort, 9001);
      expect(configFile().readAsStringSync(), contains('port = 9001'));
    });

    for (final value in ['abc', '0', '70000', '-5', '48.5']) {
      test('refuses the value "$value" and creates nothing', () {
        expect(
          () => loadConfig(dir, environment: {'LOGBOOK_API_PORT': value}),
          throwsA(
            isA<ConfigException>()
                .having(
                  (e) => e.message,
                  'message',
                  contains('LOGBOOK_API_PORT'),
                )
                .having((e) => e.line, 'line', isNull),
          ),
        );
        expect(configFile().existsSync(), isFalse);
      });
    }
  });

  group('an existing file', () {
    test('is read and never rewritten', () {
      configFile().writeAsStringSync(valid);
      final before = configFile().statSync().modified;

      final config = loadConfig(dir);

      expect(config.databasePath, '/data/logbook.sqlite');
      expect(config.apiEnabled, isFalse);
      expect(config.apiPort, 9001);
      expect(config.apiToken, 'secret');
      expect(config.logLevel, 'debug');
      expect(configFile().readAsStringSync(), valid);
      expect(configFile().statSync().modified, before);
    });

    test('keeps a relative database path next to the file', () {
      configFile().writeAsStringSync(
        '[database]\npath = "data/l.sqlite"\n'
        '[api]\nenabled = false\n',
      );

      expect(loadConfig(dir).databasePath, '${dir.path}/data/l.sqlite');
    });

    test('fills in defaults for what is left out', () {
      configFile().writeAsStringSync('[api]\ntoken = "t"\n');

      final config = loadConfig(dir);

      expect(config.databasePath, '${dir.path}/logbook.sqlite');
      expect(config.apiEnabled, isTrue);
      expect(config.apiPort, 48213);
      expect(config.logLevel, 'info');
    });

    test('needs no token while the API is off', () {
      configFile().writeAsStringSync('[api]\nenabled = false\n');

      expect(loadConfig(dir).apiEnabled, isFalse);
    });

    test('accepts any valid TOML layout, such as inline and dotted tables', () {
      configFile().writeAsStringSync('''
api = { enabled = true, port = 9100, token = "inline" }
log.level = "warn"
''');

      final config = loadConfig(dir);

      expect(config.apiPort, 9100);
      expect(config.apiToken, 'inline');
      expect(config.logLevel, 'warn');
    });

    test('accepts comments, blank lines, literal strings and escapes', () {
      configFile().writeAsStringSync('''
# top
[database] # where
path = 'C:\\data\\l.sqlite'   # literal

[api]
token = "a\\"b\\\\c"
''');

      final config = loadConfig(dir);

      expect(config.databasePath, r'C:\data\l.sqlite');
      expect(config.apiToken, r'a"b\c');
    });
  });

  group('an invalid file', () {
    void expectError(String text, int? line, String about) {
      configFile().writeAsStringSync(text);

      expect(
        () => loadConfig(dir),
        throwsA(
          isA<ConfigException>()
              .having((e) => e.line, 'line', line)
              .having((e) => e.message, 'message', contains(about))
              .having(
                (e) => e.toString(),
                'text',
                line == null ? isNot(contains('line')) : contains('line $line'),
              ),
        ),
      );
      // The broken file stays as it is.
      expect(configFile().readAsStringSync(), text);
    }

    test('names the line of an unknown key', () {
      expectError('[api]\ntoken = "t"\nspeed = 3\n', 3, 'speed');
    });

    test('names the line of an unknown table', () {
      expectError('[api]\ntoken = "t"\n\n[nope]\n', 4, 'nope');
    });

    test('rejects a key outside any table', () {
      expectError('port = 3\n', 1, 'table');
    });

    test('rejects a line that is no key and no table', () {
      expectError('[api]\nthis is wrong\n', 2, 'not valid TOML');
    });

    test('rejects a malformed table header', () {
      expectError('[api\n', 1, 'not valid TOML');
    });

    test('rejects a duplicate key and a duplicate table', () {
      expectError('[api]\nport = 1\nport = 2\n', 3, 'port');
      expectError('[api]\nport = 1\n[api]\n', 3, 'api');
    });

    test('rejects values of the wrong type', () {
      expectError('[api]\nenabled = "yes"\n', 2, 'true or false');
      expectError('[api]\nport = "80"\n', 2, 'whole number');
      expectError('[database]\npath = 5\n', 2, 'string');
    });

    test('rejects a port out of range', () {
      expectError('[api]\nport = 70000\ntoken = "t"\n', 2, '1 and 65535');
      expectError('[api]\nport = 0\ntoken = "t"\n', 2, '1 and 65535');
    });

    test('rejects an unknown log level', () {
      expectError('[log]\nlevel = "loud"\n[api]\nenabled=false\n', 2, 'level');
    });

    test('rejects an unterminated string and trailing garbage', () {
      expectError('[api]\ntoken = "abc\n', 2, 'not valid TOML');
      expectError('[api]\ntoken = "abc" x\n', 2, 'not valid TOML');
    });

    test('names the line of a bad escape sequence', () {
      expectError('[api]\ntoken = "bad \\q escape"\n', 2, 'escape');
    });

    test('names the line of a bad line after valid ones', () {
      expectError(
        '# comment\n\n[database]\npath = "a"\n\n[api]\nenabled = nope\n',
        7,
        'not valid TOML',
      );
    });

    test('rejects an empty database path', () {
      expectError('[database]\npath = ""\n[api]\nenabled = false\n', 2, 'path');
    });

    test('requires a token while the API is on', () {
      expectError('[api]\nenabled = true\n', null, 'token');
    });
  });
}
