## 0.1.1

- `defaultSocketPath` takes an optional socket file name and an optional environment variable name, so an app can keep the path and variable it already uses.

## 0.1.0

- First release. Extracted from the VIBE music player's Quick Access link.
- Unix-socket server with schema validation, id de-duplication and ready ping.
- Client and a launcher that starts the app when it is closed.
- `IpcRouter` and `IpcServer.router`: one handler per action, schema built from the registrations.
