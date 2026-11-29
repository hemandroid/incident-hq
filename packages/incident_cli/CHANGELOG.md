# Changelog

## Unreleased

- `incident bundle-symbols --blame` records who last changed each source line and copies CODEOWNERS. The server uses these files to assign tickets.
- The server engine now ships compiled. Generated server projects no longer hold engine source: they hold `config.yaml`, `.env`, a `Dockerfile` that starts from the published server image, and `releases/`. `incident engine fetch` downloads and verifies the engine for your machine, and `incident run` starts it. Set `INCIDENT_ENGINE_BINARY` to use an engine you built yourself.
- The setup page's test crash and `incident test-crash` run the compiled engine.
- Removed the adapters that rebuilt the pipeline in Dart.
- Redesigned setup page (`incident create --ui`). A pipeline view shows each service's state as you go: waiting, current, done or failed.
- Redesigned terminal wizard. Each step shows its number, a pipeline strip fills as each check passes, every prompt has help text, and a spinner shows while a check runs. When `NO_COLOR` is set, `TERM` is `dumb` or no terminal is attached, the wizard prints plain text. The finish screen recaps your settings with secrets masked.
- When a check fails, the setup page and the wizard say what to do next.
- On the setup page, going back keeps your values and passed steps, and clears failures on later steps.
- The setup page no longer sends a second test crash while the first one runs.
- `incident bundle-symbols` skips build output and dependency folders in your Apple sources.
- Swift runtime traps in Apple crashes now decode to the source line that failed.
- `incident bundle-symbols --native` skips CMake's compiler-probe binaries under `CMakeFiles/` folders.
- `incident bundle-symbols --native` on macOS reads each binary together with its dSYM, so C/C++ frames in tickets show the source file and line.

## 1.0.0

- First published release.
