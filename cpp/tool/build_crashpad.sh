#!/usr/bin/env bash
# Builds the pinned Crashpad for one target into cpp/out/<target>.
# Usage: build_crashpad.sh mac-arm64|android-arm64|linux-x64|win-x64
set -euo pipefail

target="${1:-}"
cpp="$(cd "$(dirname "$0")/.." && pwd)"
rev="$(tr -d '[:space:]' < "$cpp/CRASHPAD_VERSION")"
out="$cpp/out/$target"
# Every target needs the client library and the handler executable.
ninja_targets=(client handler crashpad_handler)
gn_args='is_debug=false'

# The pin is a commit, never a branch: a moving ref would make builds unrepeatable.
[[ "$rev" =~ ^[0-9a-f]{40}$ ]] || { echo "CRASHPAD_VERSION must hold a 40-hex commit" >&2; exit 1; }

case "$target" in
  mac-arm64) gn_args+=' target_cpu="arm64"' ;;
  # API 26: older levels lack __system_property_read_callback, which Crashpad calls.
  # -static-libstdc++: otherwise every output needs libc++_shared.so at run time.
  android-arm64)
    : "${ANDROID_NDK:?Set ANDROID_NDK}"
    gn_args+=" target_os=\"android\" target_cpu=\"arm64\" android_ndk_root=\"$ANDROID_NDK\" android_api_level=26 extra_ldflags=\"-static-libstdc++\""
    # Android has no handler executable: the trampoline loads our own shared library.
    ninja_targets=(client handler crashpad_handler_trampoline handler:crashpad_handler_main) ;;
  linux-x64) gn_args+=' target_cpu="x64" crashpad_http_transport_impl="libcurl"' ;;
  win-x64) gn_args+=' target_cpu="x64"' ;;
  *) echo "usage: $0 mac-arm64|android-arm64|linux-x64|win-x64" >&2; exit 2 ;;
esac

command -v gn >/dev/null || { echo "gn not found: put depot_tools on PATH" >&2; exit 1; }

mkdir -p "$cpp/third_party"
cd "$cpp/third_party"
[ -d crashpad ] || fetch --no-history crashpad
# A shallow checkout only has the commit it was fetched at.
git -C crashpad cat-file -e "$rev^{commit}" 2>/dev/null || git -C crashpad fetch --depth 1 origin "$rev"
git -C crashpad checkout --quiet "$rev"
gclient sync -D --no-history

cd crashpad
# gn only rewrites args.gn when they change, so a repeat run stays a no-op.
gn gen "$out" --args="$gn_args"
ninja -C "$out" "${ninja_targets[@]}"

if [ "$target" = android-arm64 ]; then
  lib="$out/libcrashpad_handler.so"
  map="$out/handler.map"
  obj="$out/obj"
  # Only CrashpadHandlerMain is exported: the trampoline dlsyms it by name.
  # Rewritten only when its text changes, so its mtime does not force a relink.
  version_script='{ global: CrashpadHandlerMain; local: *; };'
  printf '%s\n' "$version_script" | cmp -s - "$map" 2>/dev/null || printf '%s\n' "$version_script" > "$map"
  objects=(
    "$obj/handler/crashpad_handler_main.crashpad_handler_main.o"
    "$obj/handler/handler.handler_main.o"
    "$obj/tools/tool_support.tool_support.o"
  )
  archives=(
    "$obj/handler/libhandler.a" "$obj/compat/libcompat.a" "$obj/handler/libcommon.a"
    "$obj/third_party/mini_chromium/mini_chromium/base/libbase.a"
    "$obj/util/libutil.a" "$obj/client/libcommon.a" "$obj/minidump/libminidump.a"
    "$obj/minidump/libformat.a" "$obj/snapshot/libcontext.a" "$obj/snapshot/libsnapshot.a"
    "$obj/util/libnet.a" "$obj/client/libclient.a"
  )
  # Relink only when a link input is newer, keeping the second run a no-op.
  if [ ! -f "$lib" ] || [ -n "$(find "$map" "${objects[@]}" "${archives[@]}" -newer "$lib" -print -quit)" ]; then
    host="$(ls "$ANDROID_NDK/toolchains/llvm/prebuilt")"
    cxx="$ANDROID_NDK/toolchains/llvm/prebuilt/$host/bin/aarch64-linux-android26-clang++"
    # 16 KB pages: Android 15+ devices refuse libraries aligned to less.
    "$cxx" -shared -fPIC -static-libstdc++ -Wl,-z,max-page-size=16384 \
      -Wl,-soname,libcrashpad_handler.so -Wl,--no-undefined -Wl,--gc-sections \
      -Wl,--version-script="$map" -o "$lib" "${objects[@]}" \
      -Wl,--start-group "${archives[@]}" -Wl,--end-group -llog -lz
  fi
fi
