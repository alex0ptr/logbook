import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logbook_app/src/bootstrap.dart';
import 'package:logbook_app/src/config.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('logbook_boot'));
  tearDown(() => dir.deleteSync(recursive: true));

  String log() => File('${dir.path}/logs/logbook.log').readAsStringSync();

  void writeConfig(String text) =>
      File('${dir.path}/config.toml').writeAsStringSync(text);

  test('the first start creates the configuration, database and log', () {
    final app = bootstrap(dir);
    addTearDown(app.close);

    expect(File('${dir.path}/config.toml').existsSync(), isTrue);
    expect(File('${dir.path}/logbook.sqlite').existsSync(), isTrue);
    expect(app.logbook.listProjects(), isEmpty);
    expect(app.config.apiPort, 48213);
  });

  test('startup and every migration are logged', () {
    final app = bootstrap(dir);
    addTearDown(app.close);

    final lines = log().trim().split('\n');

    final starting = lines.firstWhere((l) => l.contains('event=starting'));
    expect(starting, contains('level=info'));
    for (var step = 1; step <= 5; step++) {
      expect(
        lines.where(
          (l) => l.contains('event=migrated from=${step - 1} to=$step'),
        ),
        hasLength(1),
      );
    }
    expect(lines.last, contains('event=started'));
    expect(lines.last, contains('schema=5'));
    for (final line in lines) {
      expect(line, matches(RegExp(r'^time=\d{4}-\d\d-\d\dT[\d:]+Z level=')));
    }
  });

  test('the first start says that it created the configuration', () {
    final app = bootstrap(dir);
    addTearDown(app.close);

    final lines = log().trim().split('\n');

    expect(lines.first, contains('event=config_created'));
    expect(lines[1], contains('event=starting'));
    expect(lines[1], contains('log_level=info'));
  });

  test('a later start does not', () {
    bootstrap(dir).close();
    File('${dir.path}/logs/logbook.log').deleteSync();

    final app = bootstrap(dir);
    addTearDown(app.close);

    expect(log(), isNot(contains('config_created')));
  });

  test('closing the app says that it is stopping', () async {
    final app = bootstrap(dir);

    await app.close();

    final lines = log().trim().split('\n');
    expect(lines.last, contains('event=stopping'));
  });

  test('a second start migrates nothing', () {
    bootstrap(dir).close();
    File('${dir.path}/logs/logbook.log').deleteSync();

    final app = bootstrap(dir);
    addTearDown(app.close);

    expect(log(), isNot(contains('event=migrated')));
  });

  test('the database path from the configuration is used', () {
    writeConfig(
      '[database]\npath = "moved/l.sqlite"\n[api]\nenabled = false\n',
    );

    final app = bootstrap(dir);
    addTearDown(app.close);

    expect(File('${dir.path}/moved/l.sqlite').existsSync(), isTrue);
    expect(File('${dir.path}/logbook.sqlite').existsSync(), isFalse);
  });

  test('the log level from the configuration applies', () {
    writeConfig('[log]\nlevel = "error"\n[api]\nenabled = false\n');

    final app = bootstrap(dir);
    addTearDown(app.close);

    expect(File('${dir.path}/logs/logbook.log').existsSync(), isFalse);
  });

  test('notes, descriptions and the token never reach the log', () {
    final first = bootstrap(dir);
    final project = first.logbook.createProject(
      'secret/project',
      description: 'confidential description',
    );
    first.logbook.start(project.id, note: 'confidential note');
    first.close();

    final second = bootstrap(dir);
    addTearDown(second.close);

    final text = log();
    expect(text, isNot(contains('confidential')));
    expect(text, isNot(contains('secret/project')));
    expect(text, isNot(contains(second.config.apiToken!)));
  });

  test('an invalid configuration stops the start and changes nothing', () {
    writeConfig('[api]\nport = "x"\n');

    expect(() => bootstrap(dir), throwsA(isA<ConfigException>()));

    expect(
      File('${dir.path}/config.toml').readAsStringSync(),
      '[api]\nport = "x"\n',
    );
    expect(File('${dir.path}/logbook.sqlite').existsSync(), isFalse);
    expect(Directory('${dir.path}/logs').existsSync(), isFalse);
  });

  group('the API', () {
    const token = 'zq9-unique-token';

    // The test binding answers every HTTP request with 400; these tests talk
    // to the real local server.
    setUp(() => HttpOverrides.global = null);

    Future<int> freePort() async {
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = socket.port;
      await socket.close();
      return port;
    }

    Future<void> enableApi(int port) async =>
        writeConfig('[api]\nenabled = true\nport = $port\ntoken = "$token"\n');

    Future<Map<String, Object?>> rpc(
      int port,
      String method, {
      String? bearer = token,
    }) async {
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final request = await client.post('127.0.0.1', port, '/v1/rpc');
      if (bearer != null) {
        request.headers.set('Authorization', 'Bearer $bearer');
      }
      request.write(jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': method}));
      final response = await request.close();
      return jsonDecode(await response.transform(utf8.decoder).join())
          as Map<String, Object?>;
    }

    test('is not served while it is switched off', () async {
      writeConfig('[api]\nenabled = false\n');
      final app = bootstrap(dir);
      addTearDown(app.close);

      await app.startApi();

      expect(app.server, isNull);
      expect(log(), isNot(contains('api_started')));
    });

    test(
      'is served on the configured port with the configured token',
      () async {
        final port = await freePort();
        await enableApi(port);
        final app = bootstrap(dir);
        addTearDown(app.close);

        await app.startApi();

        expect(app.server!.port, port);
        final answer = await rpc(port, 'system.info');
        expect((answer['result']! as Map)['apiVersion'], '1.2.0');
        expect(log(), contains('event=api_started port=$port'));
      },
    );

    test('changes made through it show up in the facade', () async {
      final port = await freePort();
      await enableApi(port);
      final app = bootstrap(dir);
      addTearDown(app.close);
      await app.startApi();
      final project = app.logbook.createProject('web');
      final changed = app.logbook.changes.first;

      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final request = await client.post('127.0.0.1', port, '/v1/rpc');
      request.headers.set('Authorization', 'Bearer $token');
      request.write(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'timer.start',
          'params': {'project': project.id},
        }),
      );
      await (await request.close()).drain<void>();

      await changed.timeout(const Duration(seconds: 1));
      expect(app.logbook.status()!.project.id, project.id);
    });

    test('every call is logged without params, results or the token', () async {
      final port = await freePort();
      await enableApi(port);
      final app = bootstrap(dir);
      addTearDown(app.close);
      await app.startApi();
      app.logbook.createProject('secret/project', description: 'confidential');

      await rpc(port, 'projects.list');
      await rpc(port, 'projects.list', bearer: 'wrong-token');
      await rpc(port, 'nope.nothing');

      final calls = log()
          .split('\n')
          .where((l) => l.contains('event=api_call'))
          .toList();
      expect(calls, hasLength(3));
      expect(
        calls[0],
        matches(
          RegExp(
            r'level=info event=api_call method=projects\.list '
            r'duration_ms=\d+ outcome=ok transport=rpc$',
          ),
        ),
      );
      expect(calls[1], contains('method=unknown'));
      expect(calls[1], contains('outcome=unauthorized'));
      expect(calls[1], contains('level=warn'));
      expect(calls[2], contains('method=nope.nothing'));
      expect(calls[2], contains('outcome=not_found'));
      final text = log();
      expect(text, isNot(contains('confidential')));
      expect(text, isNot(contains('secret/project')));
      expect(text, isNot(contains(token)));
      expect(text, isNot(contains('wrong-token')));
    });

    test('a port that is taken does not stop the app', () async {
      final taken = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(taken.close);
      await enableApi(taken.port);
      final app = bootstrap(dir);
      addTearDown(app.close);

      await app.startApi();

      expect(app.server, isNull);
      expect(
        log(),
        contains('level=error event=api_failed port=${taken.port}'),
      );
      expect(app.logbook.listProjects(), isEmpty);
    });

    test('is stopped when the app is closed', () async {
      final port = await freePort();
      await enableApi(port);
      final app = bootstrap(dir);
      await app.startApi();

      await app.close();

      expect(rpc(port, 'system.info'), throwsA(isA<SocketException>()));
    });
  });
}
