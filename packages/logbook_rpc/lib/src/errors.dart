/// A failed call, as JSON-RPC reports it: a fixed numeric [code] per
/// category and a stable string [kind] for `error.data.code`.
final class RpcException implements Exception {
  const RpcException(this.code, this.kind, this.message);

  /// The bearer token is missing or wrong.
  const RpcException.unauthorized()
    : this(-32001, 'unauthorized', 'The bearer token is missing or wrong.');

  /// The input breaks a rule.
  const RpcException.validation(String message)
    : this(-32002, 'validation', message);

  /// A referenced project or entry does not exist.
  const RpcException.notFound(String message)
    : this(-32003, 'not_found', message);

  /// The operation clashes with the current state.
  const RpcException.conflict(String message)
    : this(-32004, 'conflict', message);

  /// The text sent is no JSON.
  const RpcException.parseError(String message)
    : this(-32700, 'validation', message);

  /// The JSON sent is no JSON-RPC request.
  const RpcException.invalidRequest(String message)
    : this(-32600, 'validation', message);

  /// The method does not exist.
  const RpcException.methodNotFound(String method)
    : this(-32601, 'not_found', 'There is no method "$method".');

  /// The params do not fit the method.
  const RpcException.invalidParams(String message)
    : this(-32602, 'validation', message);

  /// Something went wrong that is not the caller's doing.
  const RpcException.internal()
    : this(-32603, 'internal', 'An internal error occurred.');

  final int code;

  /// `validation`, `not_found`, `conflict`, `unauthorized` or `internal`.
  final String kind;

  /// English, for the caller.
  final String message;

  Map<String, Object?> toJson() => {
    'code': code,
    'message': message,
    'data': {'code': kind},
  };

  @override
  String toString() => 'RpcException($code, $kind): $message';
}
