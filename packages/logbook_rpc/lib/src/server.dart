import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logbook_core/logbook_core.dart';

import 'api.dart';
import 'errors.dart';
import 'mcp.dart';

/// The local HTTP server of the API: JSON-RPC 2.0 on `POST /v1/rpc` and MCP
/// over Streamable HTTP on `POST /mcp`, both calling the same [Api].
///
/// It listens on 127.0.0.1 only and every request needs the bearer token.
final class RpcServer {
  RpcServer._(this._http, this._api, this._token, this._log)
    : _mcp = McpEndpoint(_api);

  /// Starts listening on [port]; 0 picks a free one, see [port].
  static Future<RpcServer> start({
    required Logbook logbook,
    required String token,
    int port = 0,
    Clock clock = const SystemClock(),
    LogbookLog log = const NoLog(),
  }) async {
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    final server = RpcServer._(
      http,
      Api(logbook: logbook, clock: clock, log: log),
      token,
      log,
    );
    http.listen(server._handle);
    log.info('api_started', {'port': http.port});
    return server;
  }

  final HttpServer _http;
  final Api _api;
  final McpEndpoint _mcp;
  final String _token;
  final LogbookLog _log;
  var _closed = false;

  /// The address the server listens on: always 127.0.0.1.
  InternetAddress get address => _http.address;

  int get port => _http.port;

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _http.close(force: true);
    _log.info('api_stopped');
  }

  /// Where a request is headed, for the log: only known routes are named,
  /// so what a stranger puts in the path never reaches it.
  static String _transport(String path) => switch (path) {
    '/v1/rpc' => 'rpc',
    '/mcp' => 'mcp',
    _ => 'other',
  };

  void _refuse(
    HttpRequest request,
    String reason, [
    Map<String, Object> more = const {},
  ]) => _log.warn('request_refused', {
    'reason': reason,
    'transport': _transport(request.uri.path),
    ...more,
  });

  static const _maxBody = 1024 * 1024;

  Future<void> _handle(HttpRequest request) async {
    final watch = Stopwatch()..start();
    try {
      if (!_authorized(request)) {
        _refuse(request, 'unauthorized');
        _report(
          null,
          watch,
          'unauthorized',
          request.uri.path == '/mcp' ? 'mcp' : 'rpc',
        );
        await _send(
          request.response,
          401,
          _errorResponse(null, const RpcException.unauthorized()),
        );
        return;
      }
      final path = request.uri.path;
      if (path != '/v1/rpc' && path != '/mcp') {
        _refuse(request, 'unknown_path');
        await _send(request.response, 404, null);
        return;
      }
      if (request.method != 'POST') {
        _refuse(request, 'method_not_allowed');
        request.response.headers.set(HttpHeaders.allowHeader, 'POST');
        await _send(request.response, 405, null);
        return;
      }
      // A web page in the browser must not be able to call the API, even
      // with a token it somehow got: only local origins are allowed.
      if (!_localOrigin(request)) {
        _refuse(request, 'foreign_origin');
        await _send(request.response, 403, null);
        return;
      }
      if (path == '/mcp') {
        await _handleMcp(request);
      } else {
        await _handleRpc(request, watch);
      }
    } on Object {
      try {
        await _send(
          request.response,
          500,
          _errorResponse(null, const RpcException.internal()),
        );
      } on Object {
        // The connection is gone; nothing left to tell.
      }
    }
  }

  /// Whether the request has no `Origin` (a program, not a web page) or one
  /// on this machine.
  bool _localOrigin(HttpRequest request) {
    final origin = request.headers.value('origin');
    if (origin == null) return true;
    final host = Uri.tryParse(origin)?.host;
    return host == 'localhost' || host == '127.0.0.1' || host == '::1';
  }

  bool _authorized(HttpRequest request) {
    final given = request.headers.value(HttpHeaders.authorizationHeader) ?? '';
    final expected = 'Bearer $_token';
    // Compare every byte, so the time does not tell how much was right.
    final a = utf8.encode(given);
    final b = utf8.encode(expected);
    var difference = a.length ^ b.length;
    for (var i = 0; i < b.length; i++) {
      difference |= (i < a.length ? a[i] : 0) ^ b[i];
    }
    return difference == 0;
  }

  Future<void> _handleRpc(HttpRequest request, Stopwatch watch) async {
    final body = await _readBody(request);
    if (body == null) {
      _refuse(request, 'body_too_large', {'limit_bytes': _maxBody});
      await _send(request.response, 413, null);
      return;
    }
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(body));
    } on FormatException {
      _log.warn('body_not_json', {'transport': 'rpc'});
      _report(null, watch, 'validation', 'rpc');
      await _send(
        request.response,
        200,
        _errorResponse(null, const RpcException.parseError('Not valid JSON.')),
      );
      return;
    }
    if (json is List) {
      _log.debug('batch_received', {'count': json.length, 'transport': 'rpc'});
      if (json.isEmpty) {
        _report(null, watch, 'validation', 'rpc');
        await _send(
          request.response,
          200,
          _errorResponse(
            null,
            const RpcException.invalidRequest('An empty batch.'),
          ),
        );
        return;
      }
      final answers = [for (final item in json) ?_process(item, 'rpc')];
      await _send(
        request.response,
        answers.isEmpty ? 204 : 200,
        answers.isEmpty ? null : answers,
      );
      return;
    }
    final answer = _process(json, 'rpc');
    await _send(request.response, answer == null ? 204 : 200, answer);
  }

  Future<void> _handleMcp(HttpRequest request) async {
    final body = await _readBody(request);
    if (body == null) {
      _refuse(request, 'body_too_large', {'limit_bytes': _maxBody});
      await _send(request.response, 413, null);
      return;
    }
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(body));
    } on FormatException {
      _log.warn('body_not_json', {'transport': 'mcp'});
      final watch = Stopwatch()..start();
      _report(null, watch, 'validation', 'mcp');
      await _send(
        request.response,
        400,
        _errorResponse(null, const RpcException.parseError('Not valid JSON.')),
      );
      return;
    }
    Object? process(Object? message) {
      final watch = Stopwatch()..start();
      try {
        return _mcp.handle(
          message,
          (method, outcome) => _report(method, watch, outcome, 'mcp'),
        );
      } on Object {
        _report(null, watch, 'internal', 'mcp');
        return _errorResponse(null, const RpcException.internal());
      }
    }

    if (json is List) {
      _log.debug('batch_received', {'count': json.length, 'transport': 'mcp'});
      final answers = [for (final message in json) ?process(message)];
      await _send(
        request.response,
        answers.isEmpty ? 202 : 200,
        answers.isEmpty ? null : answers,
      );
      return;
    }
    final answer = process(json);
    await _send(request.response, answer == null ? 202 : 200, answer);
  }

  /// Runs one request and returns its answer, or null for a notification.
  Object? _process(Object? request, String transport) {
    final watch = Stopwatch()..start();
    if (request is! Map ||
        request['jsonrpc'] != '2.0' ||
        request['method'] is! String ||
        (request.containsKey('id') &&
            request['id'] != null &&
            request['id'] is! String &&
            request['id'] is! num)) {
      _report(null, watch, 'validation', transport);
      final id =
          request is Map && (request['id'] is String || request['id'] is num)
          ? request['id']
          : null;
      return _errorResponse(
        id,
        const RpcException.invalidRequest('Not a JSON-RPC 2.0 request.'),
      );
    }
    final method = request['method']! as String;
    final isNotification = !request.containsKey('id');
    try {
      final result = _api.call(method, request['params']);
      _report(method, watch, 'ok', transport);
      return isNotification
          ? null
          : {'jsonrpc': '2.0', 'id': request['id'], 'result': result};
    } on RpcException catch (e) {
      _report(method, watch, e.kind, transport);
      return isNotification ? null : _errorResponse(request['id'], e);
    } on Object {
      _report(method, watch, 'internal', transport);
      return isNotification
          ? null
          : _errorResponse(request['id'], const RpcException.internal());
    }
  }

  /// Logs a call by method, duration, outcome and transport, never by its
  /// params or result: a success as info, a refused call as warn and a
  /// failure inside as error.
  void _report(
    String? method,
    Stopwatch watch,
    String outcome,
    String transport,
  ) {
    final fields = {
      'method': method ?? 'unknown',
      'duration_ms': watch.elapsed.inMilliseconds,
      'outcome': outcome,
      'transport': transport,
    };
    switch (outcome) {
      case 'ok':
        _log.info('api_call', fields);
      case 'internal':
        _log.error('api_call', fields);
      default:
        _log.warn('api_call', fields);
    }
  }

  static Map<String, Object?> _errorResponse(Object? id, RpcException error) =>
      {'jsonrpc': '2.0', 'id': id, 'error': error.toJson()};

  /// The body of [request], or null if it is larger than allowed. A body
  /// that is too large is still read to its end, so the sender is not cut
  /// off mid-way, up to a hard limit.
  Future<List<int>?> _readBody(HttpRequest request) async {
    final bytes = <int>[];
    var size = 0;
    await for (final chunk in request) {
      size += chunk.length;
      if (size <= _maxBody) bytes.addAll(chunk);
      if (size > 64 * _maxBody) break;
    }
    return size > _maxBody ? null : bytes;
  }

  Future<void> _send(HttpResponse response, int status, Object? json) async {
    response.statusCode = status;
    if (json != null) {
      response.headers.contentType = ContentType.json;
      response.write(jsonEncode(json));
    }
    await response.close();
  }
}
