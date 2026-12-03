import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:logbook_rpc/logbook_rpc.dart';
import 'package:test/test.dart';

const _token = 'test-token';

void main() {
  late FakeClock clock;
  late Logbook logbook;
  late RpcServer server;
  late HttpClient http;
  late RecordingLog log;

  /// The API calls the server logged, in order.
  List<LogEntry> calls() => log.named('api_call');

  setUp(() async {
    clock = FakeClock(DateTime(2026, 11, 26, 9, 0, 10));
    logbook = Logbook(store: InMemoryStore(), clock: clock);
    log = RecordingLog();
    server = await RpcServer.start(
      logbook: logbook,
      token: _token,
      clock: clock,
      log: log,
    );
    http = HttpClient();
  });

  tearDown(() async {
    http.close(force: true);
    await server.close();
    await logbook.dispose();
  });

  /// Posts [body] to [path] and returns the status and the decoded JSON
  /// answer, or null for an empty one.
  Future<(int, Object?)> post(
    Object? body, {
    String path = '/v1/rpc',
    String? token = _token,
    bool raw = false,
  }) async {
    final request = await http.post('127.0.0.1', server.port, path);
    request.headers.contentType = ContentType.json;
    if (token != null) request.headers.set('Authorization', 'Bearer $token');
    request.write(raw ? body : jsonEncode(body));
    final response = await request.close();
    final text = await response.transform(utf8.decoder).join();
    return (response.statusCode, text.isEmpty ? null : jsonDecode(text));
  }

  /// Calls [method] and returns the `result`, failing on an error.
  Future<Object?> call(String method, [Map<String, Object?>? params]) async {
    final (status, answer) = await post({
      'jsonrpc': '2.0',
      'id': 1,
      'method': method,
      'params': ?params,
    });
    expect(status, 200, reason: '$answer');
    final map = answer! as Map<String, Object?>;
    expect(map['error'], isNull, reason: '$answer');
    return map['result'];
  }

  /// Calls [method] and returns the `error` object.
  Future<Map<String, Object?>> fail(
    String method, [
    Map<String, Object?>? params,
  ]) async {
    final (_, answer) = await post({
      'jsonrpc': '2.0',
      'id': 1,
      'method': method,
      'params': ?params,
    });
    final map = answer! as Map<String, Object?>;
    expect(map['result'], isNull, reason: '$answer');
    return map['error']! as Map<String, Object?>;
  }

  group('the server', () {
    test('listens on 127.0.0.1 only', () {
      expect(server.address, InternetAddress.loopbackIPv4);
      expect(server.port, greaterThan(0));
    });

    test('rejects a request without the token', () async {
      final (status, answer) = await post({
        'jsonrpc': '2.0',
        'id': 7,
        'method': 'system.info',
      }, token: null);

      expect(status, 401);
      expect(answer, {
        'jsonrpc': '2.0',
        'id': null,
        'error': {
          'code': -32001,
          'message': 'The bearer token is missing or wrong.',
          'data': {'code': 'unauthorized'},
        },
      });
    });

    test('rejects a wrong token, however close', () async {
      for (final token in ['nope', '${_token}x', _token.substring(1), '']) {
        final (status, _) = await post({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'system.info',
        }, token: token);
        expect(status, 401, reason: token);
      }
    });

    test('rejects another authorization scheme', () async {
      final request = await http.post('127.0.0.1', server.port, '/v1/rpc');
      request.headers.set('Authorization', 'Basic $_token');
      request.write('{}');
      final response = await request.close();
      await response.drain<void>();

      expect(response.statusCode, 401);
    });

    test('only serves POST on /v1/rpc', () async {
      final get = await http.get('127.0.0.1', server.port, '/v1/rpc');
      get.headers.set('Authorization', 'Bearer $_token');
      final getResponse = await get.close();
      await getResponse.drain<void>();
      expect(getResponse.statusCode, 405);

      final (status, _) = await post({}, path: '/elsewhere');
      expect(status, 404);
    });

    test('refuses a body that is too large', () async {
      final (status, _) = await post('x' * (2 * 1024 * 1024), raw: true);

      expect(status, 413);
    });

    test('stops listening when closed', () async {
      final port = server.port;
      await server.close();

      expect(
        () => http.get('127.0.0.1', port, '/').then((r) => r.close()),
        throwsA(isA<SocketException>()),
      );
      // Closing again is harmless; the tear-down does it a second time.
    });
  });

  group('JSON-RPC', () {
    test('answers with the id of the request', () async {
      final (status, answer) = await post({
        'jsonrpc': '2.0',
        'id': 'abc',
        'method': 'system.info',
      });

      expect(status, 200);
      final map = answer! as Map<String, Object?>;
      expect(map['jsonrpc'], '2.0');
      expect(map['id'], 'abc');
      expect(map['result'], isA<Map<String, Object?>>());
    });

    test('rejects text that is no JSON', () async {
      final (status, answer) = await post('{nope', raw: true);

      expect(status, 200);
      final error = (answer! as Map)['error'] as Map;
      expect(error['code'], -32700);
      expect(error['data'], {'code': 'validation'});
    });

    test('rejects what is no request', () async {
      for (final body in [
        42,
        'text',
        {'jsonrpc': '1.0', 'id': 1, 'method': 'system.info'},
        {'jsonrpc': '2.0', 'id': 1},
        {'jsonrpc': '2.0', 'id': 1, 'method': 5},
        {'jsonrpc': '2.0', 'id': [], 'method': 'system.info'},
        <Object?>[],
      ]) {
        final (_, answer) = await post(body);
        expect(
          ((answer! as Map)['error'] as Map)['code'],
          -32600,
          reason: '$body',
        );
      }
    });

    test('rejects an unknown method', () async {
      final error = await fail('nope.nothing');

      expect(error['code'], -32601);
      expect(error['data'], {'code': 'not_found'});
      expect(error['message'], contains('nope.nothing'));
    });

    test('rejects invalid params with the reason', () async {
      final unknown = await fail('timer.status', {'extra': 1});
      expect(unknown['code'], -32602);
      expect(unknown['data'], containsPair('code', 'validation'));
      expect(unknown['message'], contains('extra'));

      final missing = await fail('timer.start');
      expect(missing['code'], -32602);
      expect(missing['message'], contains('project'));

      final wrong = await fail('timer.start', {'project': 'web'});
      expect(wrong['code'], -32602);
      expect(wrong['message'], contains('integer'));
    });

    test('rejects params that are not named', () async {
      final (_, answer) = await post({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'timer.start',
        'params': [1],
      });

      expect(((answer! as Map)['error'] as Map)['code'], -32602);
    });

    test('runs a notification without answering it', () async {
      final web = logbook.createProject('web');

      final (status, answer) = await post({
        'jsonrpc': '2.0',
        'method': 'timer.start',
        'params': {'project': web.id},
      });

      expect(status, 204);
      expect(answer, isNull);
      expect(logbook.status()?.project.id, web.id);
    });

    test('answers a batch with a batch', () async {
      final (status, answer) = await post([
        {'jsonrpc': '2.0', 'id': 1, 'method': 'system.info'},
        {'jsonrpc': '2.0', 'method': 'timer.status'},
        {'jsonrpc': '2.0', 'id': 3, 'method': 'nope'},
      ]);

      expect(status, 200);
      final list = answer! as List;
      expect(list.length, 2);
      expect((list[0] as Map)['id'], 1);
      expect(((list[1] as Map)['error'] as Map)['code'], -32601);
    });
  });

  group('methods', () {
    test('rpc.discover returns the OpenRPC document', () async {
      final document = await call('rpc.discover') as Map<String, Object?>;

      expect(document, jsonDecode(jsonEncode(openRpcDocument)));
      expect(document['openrpc'], isA<String>());
      final info = document['info']! as Map<String, Object?>;
      expect(info['title'], 'Logbook API');
      expect(info['version'], '1.2.0');
    });

    test('system.info gives the API version and the local zone', () async {
      final info = await call('system.info') as Map<String, Object?>;

      expect(info['apiVersion'], '1.2.0');
      expect(info['utcOffset'], matches(RegExp(r'^-?PT(\d+H)?(\d+M)?(0S)?$')));
      expect(info['zone'], clock.now().timeZoneName);
      final offset = clock.now().timeZoneOffset;
      expect(
        info['utcOffset'],
        offset.isNegative ? startsWith('-') : isNot(startsWith('-')),
      );
    });

    test('projects.list lists the projects with their details', () async {
      final web = logbook.createProject(
        'acme/web',
        description: 'Relaunch',
        estimate: const Duration(hours: 4),
      );
      logbook.createProject('solo');

      final projects = await call('projects.list') as List;

      expect(projects.length, 2);
      final first = projects.first as Map<String, Object?>;
      expect(first, containsPair('id', web.id));
      expect(first, containsPair('name', 'acme/web'));
      expect(first, containsPair('group', 'acme'));
      expect(first, containsPair('description', 'Relaunch'));
      expect(first, containsPair('estimate', 'PT4H'));
      expect(first, containsPair('used', 'PT0S'));
      expect(first, containsPair('archived', false));
      expect(first, containsPair('block', 'group:acme'));
      expect(first['color'], matches(RegExp(r'^#[0-9a-f]{6}$')));
      final solo = projects.last as Map<String, Object?>;
      expect(solo['group'], isNull);
      expect(solo['estimate'], isNull);
      expect(solo['used'], isNull);
      expect(solo['block'], startsWith('project:'));
    });

    test('projects.list can include archived projects and search', () async {
      logbook.createProject('acme/web', description: 'Shop');
      logbook.archiveProject(logbook.createProject('acme/old').id);

      expect(await call('projects.list'), hasLength(1));
      expect(
        await call('projects.list', {'includeArchived': true}),
        hasLength(2),
      );
      expect(await call('projects.list', {'search': 'shop'}), hasLength(1));
      expect(await call('projects.list', {'search': 'zzz'}), isEmpty);
    });

    group('timer', () {
      late Project web;

      setUp(() => web = logbook.createProject('web'));

      test('timer.status is null while nothing runs', () async {
        expect(await call('timer.status'), isNull);
      });

      test('timer.start starts the project now, in UTC', () async {
        final entry = await call('timer.start', {
          'project': web.id,
          'note': 'fix login',
        }) as Map<String, Object?>;

        expect(entry['project'], web.id);
        expect(entry['note'], 'fix login');
        expect(entry['end'], isNull);
        expect(entry['duration'], isNull);
        expect(entry['start'], formatTimestamp(DateTime(2026, 11, 26, 9)));
        expect(
          entry['start'],
          matches(RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:00Z$')),
        );
        expect(logbook.status()!.project.id, web.id);
      });

      test(
        'timer.status shows the running entry and the elapsed time',
        () async {
          await call('timer.start', {'project': web.id});
          clock.advance(const Duration(hours: 1, minutes: 7));

          final status = await call('timer.status') as Map<String, Object?>;

          expect(status['elapsed'], 'PT1H7M');
          expect((status['project']! as Map)['id'], web.id);
          expect((status['entry']! as Map)['project'], web.id);
        },
      );

      test('timer.stop completes the entry', () async {
        await call('timer.start', {'project': web.id});
        clock.advance(const Duration(hours: 1, minutes: 30));

        final entry = await call('timer.stop') as Map<String, Object?>;

        expect(entry['duration'], 'PT1H30M');
        expect(entry['end'], formatTimestamp(DateTime(2026, 11, 26, 10, 30)));
        expect(await call('timer.status'), isNull);
      });

      test(
        'timer.stop is null when nothing runs or the entry is dropped',
        () async {
          expect(await call('timer.stop'), isNull);

          await call('timer.start', {'project': web.id});
          expect(await call('timer.stop'), isNull);
        },
      );

      test('starting another project ends the running entry', () async {
        final api = logbook.createProject('api');
        await call('timer.start', {'project': web.id});
        clock.advance(const Duration(hours: 1));

        await call('timer.start', {'project': api.id});

        expect(logbook.listEntries().single.projectId, web.id);
        expect(logbook.status()!.project.id, api.id);
      });

      test('domain errors keep their category', () async {
        final unknown = await fail('timer.start', {'project': 999});
        expect(unknown['code'], -32003);
        expect(unknown['data'], {'code': 'not_found'});

        logbook.archiveProject(web.id);
        final archived = await fail('timer.start', {'project': web.id});
        expect(archived['code'], -32004);
        expect(archived['data'], {'code': 'conflict'});

        final api = logbook.createProject('api');
        final long = await fail('timer.start', {
          'project': api.id,
          'note': 'x' * 300,
        });
        expect(long['code'], anyOf(-32602, -32002));
        expect(long['data'], containsPair('code', 'validation'));
      });
    });
  });

  group('effects', () {
    test('a change made through the API reaches the change stream', () async {
      final web = logbook.createProject('web');
      final changed = logbook.changes.first;

      await call('timer.start', {'project': web.id});

      await changed.timeout(const Duration(seconds: 1));
    });

    test('every call is reported with method, duration and outcome', () async {
      final web = logbook.createProject('web');

      await call('timer.start', {'project': web.id});
      await fail('timer.start', {'project': 999});
      await post({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'system.info',
      }, token: 'bad');

      expect(calls().map((c) => c.fields['method']), [
        'timer.start',
        'timer.start',
        'unknown',
      ]);
      expect(calls().map((c) => c.fields['outcome']), [
        'ok',
        'not_found',
        'unauthorized',
      ]);
      expect(calls().every((c) => c.fields['transport'] == 'rpc'), isTrue);
      expect(
        calls().every((c) => (c.fields['duration_ms']! as int) >= 0),
        isTrue,
      );
    });

    test('the report holds no parameters', () async {
      final web = logbook.createProject('web');

      await call('timer.start', {'project': web.id, 'note': 'secret note'});

      expect(log.text, isNot(contains('secret')));
    });
  });
}
