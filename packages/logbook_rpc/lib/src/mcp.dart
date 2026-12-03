import 'dart:convert';

import 'api.dart';
import 'errors.dart';
import 'openrpc.dart';

/// The Model Context Protocol side of the API: every method of the OpenRPC
/// document is a tool, named like the method with `.` replaced by `_`, and
/// its input schema is generated from the method's parameters. A tool call
/// runs the method on the same [Api] as `/v1/rpc`.
///
/// Tools come from the document alone, so a method added there becomes a
/// tool without further code here.
final class McpEndpoint {
  McpEndpoint(this._api, {Map<String, Object?>? document})
    : _document = document ?? openRpcDocument {
    for (final method in _methods) {
      _methodOfTool[_toolName(method['name']! as String)] =
          method['name']! as String;
    }
  }

  final Api _api;
  final Map<String, Object?> _document;
  final _methodOfTool = <String, String>{};

  static const _protocolVersions = ['2025-06-18', '2025-03-26', '2024-11-05'];

  Iterable<Map<String, Object?>> get _methods =>
      (_document['methods']! as List<Object?>).cast<Map<String, Object?>>();

  Map<String, Object?> get _schemas =>
      (_document['components']! as Map<String, Object?>)['schemas']!
          as Map<String, Object?>;

  static String _toolName(String method) => method.replaceAll('.', '_');

  /// The tools, as `tools/list` returns them.
  List<Map<String, Object?>> tools() => [
    for (final method in _methods)
      {
        'name': _toolName(method['name']! as String),
        'description': [
          method['summary'],
          if (method['description'] != null) method['description'],
        ].join('\n\n'),
        'inputSchema': _inputSchema(method),
      },
  ];

  /// The JSON schema of the arguments of [method], with the shared types it
  /// uses under `$defs`.
  Map<String, Object?> _inputSchema(Map<String, Object?> method) {
    final params = (method['params']! as List<Object?>)
        .cast<Map<String, Object?>>();
    final used = <String>{};
    final properties = {
      for (final param in params)
        param['name']! as String: _withDescription(
          _rewrite(param['schema'], used) as Map<String, Object?>,
          param['description'] as String?,
        ),
    };
    final defs = <String, Object?>{};
    // Types can refer to other types, so follow the references to the end.
    var pending = used.toList();
    while (pending.isNotEmpty) {
      final name = pending.removeLast();
      if (defs.containsKey(name)) continue;
      final before = {...used};
      defs[name] = _rewrite(_schemas[name], used);
      pending.addAll(used.difference(before));
    }
    return {
      'type': 'object',
      'properties': properties,
      'required': [
        for (final param in params)
          if (param['required'] == true) param['name'],
      ],
      'additionalProperties': false,
      if (defs.isNotEmpty) r'$defs': defs,
    };
  }

  static Map<String, Object?> _withDescription(
    Map<String, Object?> schema,
    String? description,
  ) => description == null || schema.containsKey('description')
      ? schema
      : {...schema, 'description': description};

  /// [node] with every `#/components/schemas/X` reference turned into
  /// `#/$defs/X`; the names it refers to are added to [used].
  static Object? _rewrite(Object? node, Set<String> used) {
    const prefix = '#/components/schemas/';
    if (node is Map) {
      return {
        for (final MapEntry(:key, :value) in node.entries)
          key as String:
              key == r'$ref' && value is String && value.startsWith(prefix)
              ? _defRef(value.substring(prefix.length), used)
              : _rewrite(value, used),
      };
    }
    if (node is List) return [for (final item in node) _rewrite(item, used)];
    return node;
  }

  static String _defRef(String name, Set<String> used) {
    used.add(name);
    return '#/\$defs/$name';
  }

  /// Handles one JSON-RPC message of the client and returns the answer, or
  /// null if none is due: for a notification or a response of the client.
  /// [report] hears of the outcome: `ok` or the kind of the failure, with
  /// the method called, or null if it is not known.
  Object? handle(
    Object? message,
    void Function(String? method, String outcome) report,
  ) {
    if (message is! Map) {
      return _fail(
        null,
        const RpcException.invalidRequest('Not a JSON-RPC message.'),
        report,
        null,
      );
    }
    final id = message['id'];
    final method = message['method'];
    if (method == null &&
        (message.containsKey('result') || message.containsKey('error'))) {
      return null;
    }
    if (message['jsonrpc'] != '2.0' || method is! String) {
      return _fail(
        id,
        const RpcException.invalidRequest('Not a JSON-RPC 2.0 message.'),
        report,
        null,
      );
    }
    final isNotification = !message.containsKey('id');
    if (isNotification) {
      report(method, 'ok');
      return null;
    }
    try {
      final result = switch (method) {
        'initialize' => _initialize(message['params']),
        'ping' => <String, Object?>{},
        'tools/list' => _listTools(),
        'tools/call' => _callTool(message['params'], report),
        _ => throw RpcException.methodNotFound(method),
      };
      if (method != 'tools/call') report(method, 'ok');
      return {'jsonrpc': '2.0', 'id': id, 'result': result};
    } on RpcException catch (e) {
      return _fail(id, e, report, method == 'tools/call' ? null : method);
    }
  }

  Object? _fail(
    Object? id,
    RpcException error,
    void Function(String? method, String outcome) report,
    String? method,
  ) {
    report(method, error.kind);
    return {
      'jsonrpc': '2.0',
      'id': id is String || id is num ? id : null,
      'error': error.toJson(),
    };
  }

  Map<String, Object?> _listTools() {
    final list = tools();
    _api.log.debug('tools_listed', {'count': list.length});
    return {'tools': list};
  }

  Map<String, Object?> _initialize(Object? params) {
    final asked = params is Map ? params['protocolVersion'] : null;
    // Both sides speak the newest version they have in common.
    final version = _protocolVersions.contains(asked)
        ? asked as String
        : _protocolVersions.first;
    _api.log.info('mcp_initialized', {'protocol_version': version});
    return {
      'protocolVersion': version,
      'capabilities': {'tools': <String, Object?>{}},
      'serverInfo': {
        'name': 'logbook',
        'title': 'Logbook',
        'version': (_document['info']! as Map<String, Object?>)['version'],
      },
      'instructions':
          'Logbook is a time tracker. Projects are named like '
          '"customer/task"; the part before the first "/" is the group. '
          'Times go in as local time or UTC and come out as UTC; '
          'durations are ISO 8601 such as PT1H30M. Call system_info for '
          'the local UTC offset.',
    };
  }

  Map<String, Object?> _callTool(
    Object? params,
    void Function(String? method, String outcome) report,
  ) {
    final name = params is Map ? params['name'] : null;
    if (name is! String) {
      throw const RpcException.invalidParams(
        'A tool call needs the name of a tool.',
      );
    }
    final method = _methodOfTool[name];
    if (method == null) {
      throw RpcException.invalidParams('There is no tool "$name".');
    }
    try {
      final result = _api.call(
        method,
        (params as Map)['arguments'],
        transport: 'mcp',
      );
      report(method, 'ok');
      return _toolResult(jsonEncode(result), isError: false);
    } on RpcException catch (e) {
      report(method, e.kind);
      return _toolResult(
        jsonEncode({
          'error': {'code': e.kind, 'message': e.message},
        }),
        isError: true,
      );
    } on Object {
      report(method, 'internal');
      return _toolResult(
        jsonEncode({
          'error': {
            'code': 'internal',
            'message': const RpcException.internal().message,
          },
        }),
        isError: true,
      );
    }
  }

  static Map<String, Object?> _toolResult(
    String text, {
    required bool isError,
  }) => {
    'content': [
      {'type': 'text', 'text': text},
    ],
    'isError': isError,
  };
}
