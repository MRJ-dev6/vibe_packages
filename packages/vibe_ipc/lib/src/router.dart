import 'messages.dart';
import 'server.dart';

/// Registers one handler per action, so you do not write a `switch`.
///
/// Each [on] call adds the action to the schema (with its argument
/// validator) and to the handler table in one place. Use it with
/// [IpcServer.router].
///
/// ```dart
/// final router = IpcRouter()
///   ..on('open', (r) async => IpcResponse(r.id, true, 'ok'),
///       validate: (a) => a['file'] is String ? {'file': a['file']} : null)
///   ..on('next', (r) async => IpcResponse(r.id, true, 'ok'));
/// final server = IpcServer.router(path, router);
/// ```
class IpcRouter {
  final Map<String, ArgsValidator> _validators = {};
  final Map<String, IpcHandler> _handlers = {};

  /// Adds [action]. Without [validate] the action takes no arguments.
  /// Registering the same action twice, or `ping`, throws [ArgumentError].
  void on(String action, IpcHandler handler, {ArgsValidator? validate}) {
    if (action == IpcRequest.ping) {
      throw ArgumentError.value(action, 'action', 'ping is built in');
    }
    if (_handlers.containsKey(action)) {
      throw ArgumentError.value(action, 'action', 'already registered');
    }
    _handlers[action] = handler;
    _validators[action] = validate ?? IpcSchema.noArgs;
  }

  /// The schema built from the registered actions.
  IpcSchema get schema => IpcSchema(Map.unmodifiable(_validators));

  /// Runs the handler of [request]. Unknown actions answer `bad_request`.
  Future<IpcResponse> handle(IpcRequest request) {
    final h = _handlers[request.action];
    if (h == null) {
      return Future.value(IpcResponse(request.id, false, 'bad_request'));
    }
    return h(request);
  }
}
