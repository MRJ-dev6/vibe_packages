/// Single-instance local IPC over a Unix domain socket for Dart desktop apps.
///
/// One side runs an [IpcServer]. Other processes (a launcher, a CLI, a second
/// start of the same app) use an [IpcLauncher] to hand it a request, starting
/// the app first if needed. Requests are validated against a schema, carry an
/// id so a retry never runs twice, and wait for a ready signal.
///
/// ```dart
/// final server = IpcServer(
///   defaultSocketPath('myapp'),
///   IpcSchema({'open': (a) => a['file'] is String ? {'file': a['file']} : null}),
///   (r) async => IpcResponse(r.id, true, 'ok'),
/// );
/// await server.start();
/// ```
library;

export 'src/client.dart' show IpcClient, IpcLauncher, IpcOutcome, IpcPhase;
export 'src/messages.dart'
    show ArgsValidator, IpcRequest, IpcResponse, IpcSchema, ipcProtocolVersion;
export 'src/server.dart'
    show IpcAlreadyRunning, IpcHandler, IpcServer, defaultSocketPath;
export 'src/router.dart' show IpcRouter;
