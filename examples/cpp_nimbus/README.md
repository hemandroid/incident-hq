# cpp_nimbus

A small C++ desktop app that crashes on purpose, to show native crash capture (macOS and Linux).

## Build

You need CMake 3.22 or later on your `PATH`. Build Crashpad once with
`cpp/tool/build_crashpad.sh`, then from the repo root:

```sh
cmake -S examples/cpp_nimbus -B examples/cpp_nimbus/build -G Ninja \
  -DCMAKE_BUILD_TYPE=RelWithDebInfo -DCRASHPAD_OUT=$PWD/cpp/out/mac-arm64
cmake --build examples/cpp_nimbus/build
```

On Linux install `libcurl4-openssl-dev`, build Crashpad with `cpp/tool/build_crashpad.sh linux-x64` and pass `-DCRASHPAD_OUT=$PWD/cpp/out/linux-x64`; the crash database is then under `$XDG_DATA_HOME` or `~/.local/share`.

This produces `cpp_nimbus`, `crashpad_handler` and `cpp_nimbus.dSYM` in the build folder.

## Run

```sh
export INCIDENT_ENDPOINT=http://127.0.0.1:<port>/ingest INCIDENT_APP_TOKEN=<token>
examples/cpp_nimbus/build/cpp_nimbus checkout   # null pointer read (EXC_BAD_ACCESS)
examples/cpp_nimbus/build/cpp_nimbus sync       # std::abort (SIGABRT)
examples/cpp_nimbus/build/cpp_nimbus            # upload the crash from the last run
```

For a local check, run `cpp/tool/fake_ingest.py --port <port> --out <dir> --token <token>`.
The values are read from the environment and never printed.
