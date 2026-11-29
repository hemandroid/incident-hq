#!/usr/bin/env bash
# crash -> relaunch -> the fake ingest received the dump and the incident.
# Usage: e2e_desktop.sh <build dir>
set -euo pipefail

build="$(cd "$1" && pwd)"
here="$(cd "$(dirname "$0")" && pwd)"
out="$(mktemp -d)"
db="$(mktemp -d)"
fake_pid=""
trap '[ -z "$fake_pid" ] || kill "$fake_pid" 2>/dev/null || true; rm -rf "$out" "$db"' EXIT

port="$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')"
python3 "$here/../tool/fake_ingest.py" --port "$port" --out "$out" &
fake_pid=$!
for _ in $(seq 50); do
  curl -s -o /dev/null "http://127.0.0.1:$port/" && break
  sleep 0.1
done

url="http://127.0.0.1:$port"
status() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
# The fake refuses what the real route refuses.
[ "$(status -X POST "$url/ingest" -d '[]')" = 401 ] || { echo "missing token not refused"; exit 1; }
[ "$(status -X POST -H 'Authorization: Bearer wrong' "$url/ingest" -d '[]')" = 401 ] || { echo "wrong token not refused"; exit 1; }
[ "$(status -X POST -H 'Authorization: Bearer fake-token' "$url/other" -d '')" = 404 ] || { echo "unknown path not 404"; exit 1; }
[ "$(status -X POST -H 'Authorization: Bearer fake-token' -H 'Content-Type: application/octet-stream' "$url/minidump" -d 'nope')" = 400 ] || { echo "dump without MDMP magic accepted"; exit 1; }
[ -z "$(ls "$out")" ] || { echo "a refused request left files behind"; exit 1; }

export INCIDENT_DB_DIR="$db" INCIDENT_ENDPOINT="$url/ingest" INCIDENT_APP_TOKEN=fake-token
if "$build/crash_once" crash; then echo "crash run exited cleanly"; exit 1; fi
"$build/crash_once" upload

dumps=("$out"/*.dmp)
[ "${#dumps[@]}" = 1 ] && [ "$(head -c 4 "${dumps[0]}")" = MDMP ] || { echo "expected one MDMP dump"; exit 1; }
id="$(basename "${dumps[0]}" .dmp)"
[ "$(wc -l < "$out/incidents.jsonl" | tr -d " ")" = 1 ] || { echo "expected one incident"; exit 1; }
line="$(cat "$out/incidents.jsonl")"
for want in '"runtime": "native"' '"source": "nativeCrash"' "\"minidump\": \"$id\""; do
  [[ "$line" == *"$want"* ]] || { echo "incident misses $want"; exit 1; }
done
# The delivered report is deleted, so a third launch uploads nothing.
"$build/crash_once" upload
[ "$(ls "$out"/*.dmp | wc -l | tr -d " ")" = 1 ] || { echo "a delivered dump was uploaded again"; exit 1; }
echo "e2e_desktop: ok"
