#!/usr/bin/env bash
# Fetches dependencies for every Dart and Flutter package in the repository,
# so editors and `dart analyze` resolve imports after a clone or a pull.
set -euo pipefail
cd "$(dirname "$0")/.."

failed=0
while IFS= read -r spec; do
  dir="$(dirname "$spec")"
  if grep -qE '^\s+sdk: flutter' "$spec"; then tool=flutter; else tool=dart; fi
  if (cd "$dir" && "$tool" pub get >/dev/null 2>&1); then
    echo "ok   $dir"
  else
    echo "FAIL $dir (run: cd $dir && $tool pub get)" >&2
    failed=1
  fi
done < <(git ls-files '*pubspec.yaml' | sort)
exit "$failed"
