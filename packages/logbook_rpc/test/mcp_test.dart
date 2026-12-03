import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:logbook_rpc/logbook_rpc.dart';
import 'package:logbook_rpc/src/api.dart';
import 'package:logbook_rpc/src/mcp.dart';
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

  /// Posts [body] to [path] and returns the status and decoded answer.
  Future<(int, Object?)> post(
    Object? body, {
    String path = '/mcp',
    String? token = _token,
    Map<String, String> headers = const {},
    bool raw = false,
  }) async {
    final request = await http.post('127.0.0.1', server.port, path);
    request.headers.contentType = ContentType.json;
    request.headers.set('Accept', 'application/json, text/event-stream');
    if (token != null) request.headers.set('Authorization', 'Bearer $token');
    headers.forEach(request.headers.set);
    request.write(raw ? body : jsonEncode(body));
    final response = await request.close();
    final text = await response.transform(utf8.decoder).join();
    return (response.statusCode, text.isEmpty ? null : jsonDecode(text));
  }

  var nextId = 0;

  /// Sends the MCP request [method] and returns the whole answer.
  Future<Map<String, Object?>> mcp(String method, [Object? params]) async {
    final (status, answer) = await post({
      'jsonrpc': '2.0',
      'id': ++nextId,
      'method': method,
      'params': ?params,
    });
    expect(status, 200, reason: '$answer');
    return answer! as Map<String, Object?>;
  }

  /// Calls the tool [name] and returns its result.
  Future<Map<String, Object?>> tool(
    String name, [
    Map<String, Object?>? arguments,
  ]) async {
    final answer = await mcp('tools/call', {
      'name': name,
      'arguments': ?arguments,
    });
    expect(answer['error'], isNull, reason: '$answer');
    return answer['result']! as Map<String, Object?>;
  }

  /// The JSON a tool result carries as text.
  Object? payload(Map<String, Object?> result) {
    final content = (result['content']! as List).cast<Map<String, Object?>>();
    expect(content, hasLength(1));
    expect(content.single['type'], 'text');
    return jsonDecode(content.single['text']! as String);
  }

  group('the endpoint', () {
    test('rejects a request without the token', () async {
      final (status, answer) = await post({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'ping',
      }, token: null);

      expect(status, 401);
      expect(((answer! as Map)['error'] as Map)['data'], {
        'code': 'unauthorized',
      });
    });

    test('rejects a wrong token', () async {
      final (status, _) = await post({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'ping',
      }, token: 'nope');

      expect(status, 401);
    });

    test('only serves POST', () async {
      for (final method in ['GET', 'DELETE']) {
        final request = await http.open(
          method,
          '127.0.0.1',
          server.port,
          '/mcp',
        );
        request.headers.set('Authorization', 'Bearer $_token');
        final response = await request.close();
        await response.drain<void>();

        expect(response.statusCode, 405, reason: method);
        expect(response.headers.value('allow'), 'POST');
      }
    });

    test(
      'refuses a browser page from another origin, allows local ones',
      () async {
        final ping = {'jsonrpc': '2.0', 'id': 1, 'method': 'ping'};

        final (foreign, _) = await post(
          ping,
          headers: {'Origin': 'https://evil.example'},
        );
        expect(foreign, 403);

        for (final origin in [
          'http://localhost:3000',
          'http://127.0.0.1:8080',
          'http://[::1]:9',
        ]) {
          final (status, _) = await post(ping, headers: {'Origin': origin});
          expect(status, 200, reason: origin);
        }
      },
    );

    test('answers invalid JSON with 400 and a JSON-RPC error', () async {
      final (status, answer) = await post('{nope', raw: true);

      expect(status, 400);
      expect(((answer! as Map)['error'] as Map)['code'], -32700);
    });

    test('rejects an unknown MCP method', () async {
      final answer = await mcp('resources/list');

      expect((answer['error']! as Map)['code'], -32601);
    });

    test('answers a notification with 202 and no body', () async {
      final (status, answer) = await post({
        'jsonrpc': '2.0',
        'method': 'notifications/initialized',
      });

      expect(status, 202);
      expect(answer, isNull);
    });

    test('answers a response from the client with 202', () async {
      final (status, _) = await post({'jsonrpc': '2.0', 'id': 1, 'result': {}});

      expect(status, 202);
    });

    test('answers a batch with a batch', () async {
      final (status, answer) = await post([
        {'jsonrpc': '2.0', 'id': 1, 'method': 'ping'},
        {'jsonrpc': '2.0', 'method': 'notifications/initialized'},
        {'jsonrpc': '2.0', 'id': 3, 'method': 'ping'},
      ]);

      expect(status, 200);
      expect((answer! as List).map((a) => (a as Map)['id']), [1, 3]);
    });
  });

  group('the handshake', () {
    test('initialize announces tools and names the server', () async {
      final answer = await mcp('initialize', {
        'protocolVersion': '2025-06-18',
        'capabilities': <String, Object?>{},
        'clientInfo': {'name': 'test', 'version': '1'},
      });

      final result = answer['result']! as Map<String, Object?>;
      expect(result['protocolVersion'], '2025-06-18');
      expect((result['capabilities']! as Map).keys, ['tools']);
      expect((result['serverInfo']! as Map)['name'], 'logbook');
      expect((result['serverInfo']! as Map)['version'], '1.2.0');
      expect(result['instructions'], isA<String>());
    });

    test('initialize agrees on a version both sides know', () async {
      Future<Object?> negotiated(String version) async =>
          ((await mcp('initialize', {
                'protocolVersion': version,
                'capabilities': <String, Object?>{},
                'clientInfo': {'name': 'test', 'version': '1'},
              }))['result']!
              as Map)['protocolVersion'];

      expect(await negotiated('2025-03-26'), '2025-03-26');
      expect(await negotiated('2024-11-05'), '2024-11-05');
      expect(await negotiated('2099-01-01'), '2025-06-18');
    });

    test('ping answers with an empty result', () async {
      expect((await mcp('ping'))['result'], <String, Object?>{});
    });
  });

  group('tools/list', () {
    late List<Map<String, Object?>> tools;
    final document = openRpcDocument;
    final methods = [
      for (final m in document['methods']! as List<Object?>)
        m! as Map<String, Object?>,
    ];

    setUp(() async {
      final result =
          (await mcp('tools/list'))['result']! as Map<String, Object?>;
      tools = (result['tools']! as List).cast<Map<String, Object?>>();
    });

    test('has one tool per method, named with the dot replaced', () {
      expect(tools.map((t) => t['name']).toSet(), {
        for (final m in methods) (m['name']! as String).replaceAll('.', '_'),
      });
      expect(tools, hasLength(methods.length));
      expect(tools.map((t) => t['name']), contains('projects_create'));
      expect(tools.map((t) => t['name']), contains('rpc_discover'));
    });

    test('names are valid tool names', () {
      for (final tool in tools) {
        expect(tool['name'], matches(RegExp(r'^[a-zA-Z0-9_-]{1,64}$')));
      }
    });

    test('every tool has a description from the contract', () {
      for (final method in methods) {
        final tool = tools.firstWhere(
          (t) => t['name'] == (method['name']! as String).replaceAll('.', '_'),
        );

        expect(tool['description'], startsWith(method['summary']! as String));
      }
    });

    test('the input schema is generated from the method params', () {
      for (final method in methods) {
        final tool = tools.firstWhere(
          (t) => t['name'] == (method['name']! as String).replaceAll('.', '_'),
        );
        final schema = tool['inputSchema']! as Map<String, Object?>;
        final params = (method['params']! as List).cast<Map<String, Object?>>();

        expect(schema['type'], 'object', reason: '${method['name']}');
        expect((schema['properties']! as Map).keys.toSet(), {
          for (final p in params) p['name'],
        }, reason: '${method['name']}');
        expect((schema['required']! as List).toSet(), {
          for (final p in params)
            if (p['required'] == true) p['name'],
        }, reason: '${method['name']}');
        expect(schema['additionalProperties'], false);
      }
    });

    test('every tool takes each param of its method with the same schema', () {
      // The tools must never fall behind the contract: not a param, not a
      // limit such as a maximum length or number of items.
      Object? normalized(Object? schema) => jsonDecode(
        jsonEncode(schema).replaceAll('#/components/schemas/', r'#/$defs/'),
      );
      for (final method in methods) {
        final tool = tools.firstWhere(
          (t) => t['name'] == (method['name']! as String).replaceAll('.', '_'),
        );
        final properties =
            (tool['inputSchema']! as Map)['properties']!
                as Map<String, Object?>;
        for (final param
            in (method['params']! as List).cast<Map<String, Object?>>()) {
          final schema = Map<String, Object?>.of(
            param['schema']! as Map<String, Object?>,
          );
          final property = Map<String, Object?>.of(
            properties[param['name']]! as Map<String, Object?>,
          );
          // A description of the param comes along unless the type has one.
          if (!schema.containsKey('description')) {
            property.remove('description');
          }
          expect(
            property,
            normalized(schema),
            reason: '${method['name']} ${param['name']}',
          );
        }
      }
    });

    test('entries_create and entries_update take external IDs', () {
      for (final name in ['entries_create', 'entries_update']) {
        final tool = tools.firstWhere((t) => t['name'] == name);
        final properties =
            (tool['inputSchema']! as Map)['properties']!
                as Map<String, Object?>;
        final ids = properties['externalIds']! as Map<String, Object?>;

        expect(ids['type'], 'array', reason: name);
        expect(ids['maxItems'], 16, reason: name);
        expect(ids['uniqueItems'], true, reason: name);
        expect(ids['items'], {
          'type': 'string',
          'minLength': 1,
          'maxLength': 128,
        }, reason: name);
        expect(
          ((tool['inputSchema']! as Map)['required']! as List),
          isNot(contains('externalIds')),
          reason: name,
        );
      }
    });

    test('parameter descriptions and shared types come along', () {
      final tool = tools.firstWhere((t) => t['name'] == 'entries_create');
      final schema = tool['inputSchema']! as Map<String, Object?>;
      final properties = schema['properties']! as Map<String, Object?>;

      expect(
        (properties['start']! as Map)['description'],
        'When the entry starts.',
      );
      expect((properties['start']! as Map)[r'$ref'], r'#/$defs/Timestamp');
      expect(
        (schema[r'$defs']! as Map).keys,
        containsAll(['Id', 'Timestamp', 'Duration']),
      );
    });

    test('every reference points into the schema itself and resolves', () {
      void check(Object? node, Map<String, Object?> defs) {
        if (node is Map) {
          final ref = node[r'$ref'];
          if (ref != null) {
            expect(ref, startsWith(r'#/$defs/'));
            expect(defs, contains((ref as String).substring(8)), reason: ref);
          }
          for (final value in node.values) {
            check(value, defs);
          }
        } else if (node is List) {
          for (final value in node) {
            check(value, defs);
          }
        }
      }

      for (final tool in tools) {
        final schema = tool['inputSchema']! as Map<String, Object?>;
        check(schema, (schema[r'$defs'] as Map?)?.cast() ?? {});
        expect(jsonEncode(schema), isNot(contains('components/schemas')));
      }
    });

    test('a tool of a method without params takes no arguments', () {
      final tool = tools.firstWhere((t) => t['name'] == 'timer_status');
      final schema = tool['inputSchema']! as Map<String, Object?>;

      expect(schema['properties'], isEmpty);
      expect(schema['required'], isEmpty);
    });

    test('a method added to the document becomes a tool without more code', () {
      final extended = <String, Object?>{
        ...openRpcDocument,
        'methods': [
          ...methods,
          {
            'name': 'reports.weekly',
            'summary': 'A future method.',
            'params': [
              {
                'name': 'week',
                'required': true,
                'schema': {'type': 'integer'},
              },
            ],
            'result': {
              'name': 'report',
              'schema': {'type': 'object'},
            },
          },
        ],
      };

      final list = McpEndpoint(
        Api(logbook: logbook, clock: clock),
        document: extended,
      ).tools();

      final tool = list.firstWhere((t) => t['name'] == 'reports_weekly');
      expect((tool['inputSchema']! as Map)['required'], ['week']);
    });
  });

  group('tools/call', () {
    test('runs the method on the same facade as /v1/rpc', () async {
      final result = await tool('projects_create', {
        'name': 'acme/web',
        'description': 'Relaunch',
        'estimate': 'PT4H',
      });

      expect(result['isError'], false);
      final project = payload(result)! as Map<String, Object?>;
      expect(project['name'], 'acme/web');
      expect(project['estimate'], 'PT4H');
      expect(logbook.listProjects().single.name, 'acme/web');

      final listed = payload(await tool('projects_list')) as List;
      expect(listed.single, project);
    });

    test('returns the same JSON as the JSON-RPC method', () async {
      final web = logbook.createProject('web');
      clock.set(DateTime(2026, 11, 26, 9));
      logbook.start(web.id);
      clock.advance(const Duration(minutes: 30));

      final viaMcp = payload(await tool('timer_status'));
      final viaApi = Api(
        logbook: logbook,
        clock: clock,
      ).call('timer.status', null);

      expect(viaMcp, jsonDecode(jsonEncode(viaApi)));
    });

    test('a tool without arguments may leave them out', () async {
      expect(payload(await tool('timer_status')), isNull);
      expect(
        payload(await tool('system_info')),
        containsPair('apiVersion', '1.2.0'),
      );
    });

    test('rpc_discover returns the contract', () async {
      final document =
          payload(await tool('rpc_discover'))! as Map<String, Object?>;

      expect(document['info'], containsPair('title', 'Logbook API'));
    });

    test('a change made through MCP reaches the change stream', () async {
      final web = logbook.createProject('web');
      final changed = logbook.changes.first;

      await tool('timer_start', {'project': web.id});

      await changed.timeout(const Duration(seconds: 1));
      expect(logbook.status()!.project.id, web.id);
    });

    test('entries and times work like in the JSON-RPC API', () async {
      final web = logbook.createProject('web');

      final entry =
          payload(
                await tool('entries_create', {
                  'project': web.id,
                  'start': '2026-11-26T09:00:00',
                  'duration': 'PT1H30M',
                }),
              )!
              as Map<String, Object?>;

      expect(entry['duration'], 'PT1H30M');
      expect(entry['start'], formatTimestamp(DateTime(2026, 11, 26, 9)));
    });

    test('external IDs are set, returned, replaced and removed', () async {
      final web = logbook.createProject('web');
      Future<List<Object?>> listed() async =>
          (payload(
                    await tool('entries_list', {
                      'from': '2026-11-26T00:00:00',
                      'to': '2026-11-27T00:00:00',
                    }),
                  )!
                  as List)
              .map((e) => (e! as Map)['externalIds'])
              .toList();

      final entry =
          payload(
                await tool('entries_create', {
                  'project': web.id,
                  'start': '2026-11-26T09:00:00',
                  'duration': 'PT1H',
                  'externalIds': [
                    'urn:tyme:record:TEST',
                    'urn:toggl:time-entry:7',
                  ],
                }),
              )!
              as Map<String, Object?>;
      expect(entry['externalIds'], [
        'urn:tyme:record:TEST',
        'urn:toggl:time-entry:7',
      ]);
      expect(await listed(), [
        ['urn:tyme:record:TEST', 'urn:toggl:time-entry:7'],
      ]);

      await tool('entries_update', {
        'id': entry['id'],
        'externalIds': ['urn:tyme:record:TEST'],
      });
      expect(await listed(), [
        ['urn:tyme:record:TEST'],
      ]);

      await tool('entries_update', {
        'id': entry['id'],
        'externalIds': <String>[],
      });
      expect(await listed(), [isEmpty]);
    });

    test('external IDs that break a limit are a tool error', () async {
      final web = logbook.createProject('web');

      for (final ids in [
        ['x' * 129],
        ['a', 'a'],
        [for (var i = 0; i < 17; i++) 'id-$i'],
      ]) {
        final result = await tool('entries_create', {
          'project': web.id,
          'start': '2026-11-26T09:00:00',
          'duration': 'PT1H',
          'externalIds': ids,
        });
        expect(result['isError'], true, reason: '$ids');
      }
      expect(logbook.listEntries(), isEmpty);
    });

    group('a failure is a tool result with isError', () {
      Future<Map<String, Object?>> error(
        String name,
        Map<String, Object?> arguments,
      ) async {
        final result = await tool(name, arguments);
        expect(result['isError'], true, reason: '$result');
        return (payload(result)! as Map<String, Object?>)['error']!
            as Map<String, Object?>;
      }

      test('not found', () async {
        final failure = await error('timer_start', {'project': 99});

        expect(failure['code'], 'not_found');
        expect(failure['message'], contains('99'));
      });

      test('conflict', () async {
        final web = logbook.createProject('web');
        logbook.archiveProject(web.id);

        expect(
          (await error('timer_start', {'project': web.id}))['code'],
          'conflict',
        );
      });

      test('validation', () async {
        expect(
          (await error('projects_create', {'name': 'acme web'}))['code'],
          'validation',
        );
      });

      test('arguments that do not fit the schema', () async {
        final failure = await error('timer_start', {'project': 'web'});

        expect(failure['code'], 'validation');
        expect(failure['message'], contains('integer'));
        expect(
          (await error('timer_start', {
            'project': 1,
            'extra': true,
          }))['message'],
          contains('extra'),
        );
        expect(
          (await error('timer_start', <String, Object?>{}))['message'],
          contains('project'),
        );
      });
    });

    test('an unknown tool is a protocol error', () async {
      final answer = await mcp('tools/call', {'name': 'nope_nothing'});

      expect((answer['error']! as Map)['code'], -32602);
      expect((answer['error']! as Map)['message'], contains('nope_nothing'));
    });

    test('a call without a tool name is a protocol error', () async {
      expect(((await mcp('tools/call', {}))['error']! as Map)['code'], -32602);
      expect(((await mcp('tools/call'))['error']! as Map)['code'], -32602);
    });
  });

  group('reporting', () {
    test('a tool call is reported by its contract method and the mcp '
        'transport', () async {
      final web = logbook.createProject('web');

      await tool('timer_start', {'project': web.id, 'note': 'secret note'});
      await tool('timer_start', {'project': 999});
      await mcp('tools/list');

      expect(calls().map((c) => c.fields['method']), [
        'timer.start',
        'timer.start',
        'tools/list',
      ]);
      expect(calls().map((c) => c.fields['outcome']), [
        'ok',
        'not_found',
        'ok',
      ]);
      expect(calls().every((c) => c.fields['transport'] == 'mcp'), isTrue);
      expect(log.text, isNot(contains('secret')));
    });

    test('an unauthorized call is reported too', () async {
      await post({'jsonrpc': '2.0', 'id': 1, 'method': 'ping'}, token: 'bad');

      expect(calls().single.fields['outcome'], 'unauthorized');
      expect(calls().single.fields['transport'], 'mcp');
    });
  });
}
