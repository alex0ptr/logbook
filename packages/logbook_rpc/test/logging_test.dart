import 'dart:convert';
import 'dart:io';

import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:logbook_rpc/logbook_rpc.dart';
import 'package:test/test.dart';

const _token = 'secret-token-value';

/// A clock that can be told to fail, to make a call blow up inside.
final class _FlakyClock implements Clock {
  _FlakyClock(this.inner);

  final FakeClock inner;
  var failing = false;

  @override
  DateTime now() {
    if (failing) throw StateError('secret reason');
    return inner.now();
  }
}

void main() {
  late _FlakyClock clock;
  late Logbook logbook;
  late RecordingLog log;
  late RpcServer server;
  late HttpClient http;

  setUp(() async {
    clock = _FlakyClock(FakeClock(DateTime(2026, 11, 26, 9)));
    log = RecordingLog();
    logbook = Logbook(store: InMemoryStore(), clock: clock);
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

  Future<int> send(
    Object? body, {
    String path = '/v1/rpc',
    String method = 'POST',
    String? token = _token,
    Map<String, String> headers = const {},
    bool raw = false,
  }) async {
    final request = await http.open(method, '127.0.0.1', server.port, path);
    if (token != null) request.headers.set('Authorization', 'Bearer $token');
    headers.forEach(request.headers.set);
    request.write(raw ? body : jsonEncode(body));
    final response = await request.close();
    await response.drain<void>();
    return response.statusCode;
  }

  Map<String, Object?> rpc(String method, [Map<String, Object?>? params]) => {
    'jsonrpc': '2.0',
    'id': 1,
    'method': method,
    'params': ?params,
  };

  Map<String, Object> only(String event) {
    final found = log.named(event);
    expect(found, hasLength(1), reason: '$event in:\n${log.text}');
    return found.single.fields;
  }

  group('the server says', () {
    test('that it is listening, on which port', () {
      expect(only('api_started'), {'port': server.port});
      expect(log.named('api_started').single.level, 'info');
    });

    test('that it stopped', () async {
      await server.close();

      expect(log.named('api_stopped'), hasLength(1));
    });

    test(
      'that it refused a request without the right token, never the token',
      () async {
        await send(rpc('system.info'), token: 'wrong-token');
        await send(rpc('ping'), path: '/mcp', token: null);

        expect(log.named('request_refused').map((e) => e.fields), [
          {'reason': 'unauthorized', 'transport': 'rpc'},
          {'reason': 'unauthorized', 'transport': 'mcp'},
        ]);
        expect(log.named('request_refused').first.level, 'warn');
        expect(log.text, isNot(contains('wrong-token')));
        expect(log.text, isNot(contains(_token)));
      },
    );

    test('that it refused a foreign origin', () async {
      await send(
        rpc('system.info'),
        headers: {'Origin': 'https://evil.example'},
      );

      expect(only('request_refused'), {
        'reason': 'foreign_origin',
        'transport': 'rpc',
      });
      expect(log.text, isNot(contains('evil')));
    });

    test('that it refused the wrong HTTP method', () async {
      await send('', raw: true, method: 'GET');

      expect(only('request_refused'), {
        'reason': 'method_not_allowed',
        'transport': 'rpc',
      });
    });

    test('that it refused a body that is too large, with the limit', () async {
      await send('x' * (2 * 1024 * 1024), raw: true);

      expect(only('request_refused'), {
        'reason': 'body_too_large',
        'transport': 'rpc',
        'limit_bytes': 1024 * 1024,
      });
    });

    test('that a path is unknown, without the path', () async {
      await send(rpc('system.info'), path: '/secret/place');

      expect(only('request_refused'), {
        'reason': 'unknown_path',
        'transport': 'other',
      });
      expect(log.text, isNot(contains('secret')));
    });

    test('how large a batch is', () async {
      await send([rpc('system.info'), rpc('timer.status'), rpc('system.info')]);

      expect(only('batch_received'), {'count': 3, 'transport': 'rpc'});
      expect(log.named('batch_received').single.level, 'debug');
    });

    test('that the body was no JSON', () async {
      await send('{nope', raw: true);

      expect(only('body_not_json'), {'transport': 'rpc'});
      expect(log.named('body_not_json').single.level, 'warn');
    });
  });

  group('a call', () {
    test(
      'whose params do not fit is logged by method and number of problems',
      () async {
        await send(rpc('timer.start', {'project': 'web', 'extra': 1}));

        expect(only('params_rejected'), {
          'method': 'timer.start',
          'problems': 2,
        });
        expect(log.named('params_rejected').single.level, 'warn');
        expect(log.text, isNot(contains('"web"')));
      },
    );

    test(
      'that blows up inside is an error by type, never by message',
      () async {
        final web = logbook.createProject('web');
        clock.failing = true;

        final status = await send(rpc('timer.start', {'project': web.id}));

        expect(status, 200);
        expect(only('internal_error'), {
          'method': 'timer.start',
          'error_type': 'StateError',
          'transport': 'rpc',
        });
        expect(log.named('internal_error').single.level, 'error');
        expect(log.text, isNot(contains('secret reason')));
      },
    );

    test('is logged by method at debug before it runs', () async {
      await send(rpc('system.info'));

      expect(only('method_called'), {'method': 'system.info', 'params': 0});
      expect(log.named('method_called').single.level, 'debug');
    });
  });

  group('MCP', () {
    test('initialize and tools/list are logged', () async {
      await send({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {'protocolVersion': '2025-03-26'},
      }, path: '/mcp');
      await send({
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'tools/list',
      }, path: '/mcp');

      expect(only('mcp_initialized'), {'protocol_version': '2025-03-26'});
      expect(log.named('mcp_initialized').single.level, 'info');
      expect(only('tools_listed'), {'count': 17});
    });

    test('a tool call that blows up inside is an error by type', () async {
      final web = logbook.createProject('web');
      clock.failing = true;

      await send({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'tools/call',
        'params': {
          'name': 'timer_start',
          'arguments': {'project': web.id},
        },
      }, path: '/mcp');

      expect(only('internal_error'), {
        'method': 'timer.start',
        'error_type': 'StateError',
        'transport': 'mcp',
      });
      expect(log.text, isNot(contains('secret reason')));
    });

    test(
      'a tool call with bad arguments is a rejected parameter set',
      () async {
        await send({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'tools/call',
          'params': {
            'name': 'timer_start',
            'arguments': {'project': 'web'},
          },
        }, path: '/mcp');

        expect(only('params_rejected'), {
          'method': 'timer.start',
          'problems': 1,
        });
      },
    );
  });

  test('free text sent by a client never reaches the log', () async {
    await send(
      rpc('projects.create', {
        'name': 'secret-customer/secret-project',
        'description': 'secret description',
      }),
    );
    final id = logbook.listProjects().single.id;
    await send(rpc('timer.start', {'project': id, 'note': 'secret note'}));
    await send(
      rpc('projects.update', {'id': id, 'description': 'more secret'}),
    );

    expect(log.text.toLowerCase(), isNot(contains('secret')));
    expect(log.entries, isNotEmpty);
  });
}
