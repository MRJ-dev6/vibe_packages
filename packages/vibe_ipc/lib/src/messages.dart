/// Protocol version carried by every message. A message with another
/// version is refused.
const int ipcProtocolVersion = 1;

/// Checks and cleans the arguments of one action. Return the cleaned map
/// (only keys you want to pass on), or null to refuse the request.
typedef ArgsValidator = Map<String, dynamic>? Function(
    Map<String, dynamic> args);

/// The actions a server accepts, each with its argument validator.
///
/// `ping` is built in and needs no entry. Any action not listed here is
/// refused before your handler sees it.
class IpcSchema {
  /// Creates a schema from [actions].
  const IpcSchema(this.actions);

  /// Action name to validator.
  final Map<String, ArgsValidator> actions;

  /// An action that takes no arguments.
  static Map<String, dynamic>? noArgs(Map<String, dynamic> args) => const {};
}

/// One request: an [id], an [action] name and its [args].
class IpcRequest {
  /// Creates a request. [id] must be 1 to 64 characters of letters, digits
  /// and `_ . : -`.
  const IpcRequest(this.id, this.action, [this.args = const {}]);

  /// Unique id. Sending the same id again never runs the action twice.
  final String id;

  /// Action name, for example `play`.
  final String action;

  /// Action arguments (JSON values).
  final Map<String, dynamic> args;

  /// The reserved action used to check that the other side is up and ready.
  static const ping = 'ping';

  /// JSON form sent over the socket.
  Map<String, dynamic> toJson() => {
        'v': ipcProtocolVersion,
        'id': id,
        'action': action,
        'args': args,
      };

  /// Parses and validates a decoded JSON message against [schema].
  /// Returns null for anything that is not a valid request.
  static IpcRequest? parse(Object? raw, IpcSchema schema) {
    if (raw is! Map) return null;
    if (raw['v'] != ipcProtocolVersion) return null;
    final id = raw['id'];
    if (id is! String || !_idPattern.hasMatch(id) || id.length > 64) {
      return null;
    }
    final action = raw['action'];
    if (action is! String) return null;
    final rawArgs = raw['args'] ?? const {};
    if (rawArgs is! Map) return null;
    final args = Map<String, dynamic>.from(rawArgs);
    if (action == ping) return IpcRequest(id, ping);
    final v = schema.actions[action];
    if (v == null) return null;
    final clean = v(args);
    if (clean == null) return null;
    return IpcRequest(id, action, clean);
  }

  static final _idPattern = RegExp(r'^[A-Za-z0-9_.:-]+$');
}

/// The answer to one request.
class IpcResponse {
  /// Creates a response.
  const IpcResponse(this.id, this.ok, this.code,
      {this.ready = false, this.text = '', this.data = const {}});

  /// Id of the request this answers (empty for a malformed request).
  final String id;

  /// True when the action succeeded.
  final bool ok;

  /// True when the server is ready. Only meaningful for `ping`.
  final bool ready;

  /// Short machine code: `ok`, `not_ready`, `bad_request`, `failed`, or your own.
  final String code;

  /// Optional human text.
  final String text;

  /// Optional JSON data returned by the handler.
  final Map<String, dynamic> data;

  /// JSON form sent over the socket.
  Map<String, dynamic> toJson() => {
        'v': ipcProtocolVersion,
        'id': id,
        'ok': ok,
        'ready': ready,
        'code': code,
        'text': text,
        'data': data,
      };

  /// Reads a response from decoded JSON.
  factory IpcResponse.fromJson(Map<String, dynamic> j) => IpcResponse(
        '${j['id']}',
        j['ok'] == true,
        '${j['code']}',
        ready: j['ready'] == true,
        text: '${j['text'] ?? ''}',
        data: j['data'] is Map
            ? Map<String, dynamic>.from(j['data'] as Map)
            : const {},
      );
}
