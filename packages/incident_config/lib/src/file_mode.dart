import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

// dart:io has no chmod, and the server image (`FROM scratch`) has no chmod
// binary to spawn, so libc's chmod is called directly. dart:ffi alone, no
// package:ffi: the C string is built with libc's own malloc and free.
final _libc = DynamicLibrary.process();
final _chmod = _libc.lookupFunction<Int32 Function(Pointer<Uint8>, Uint32),
    int Function(Pointer<Uint8>, int)>('chmod');
final _malloc = _libc.lookupFunction<Pointer<Uint8> Function(IntPtr),
    Pointer<Uint8> Function(int)>('malloc');
final _free = _libc.lookupFunction<Void Function(Pointer<Uint8>),
    void Function(Pointer<Uint8>)>('free');

/// Sets [path]'s POSIX [mode] (e.g. `0x180` for 0600). Call it before the
/// first private byte lands: chmod after a write leaves a window where the
/// umask (usually 644) lets other users read it. Windows has no mode bits;
/// the user-profile ACL is the boundary there, so it is a no-op.
void chmodPrivate(String path, int mode) {
  if (Platform.isWindows) return;
  final bytes = utf8.encode(path);
  final cPath = _malloc(bytes.length + 1);
  if (cPath == nullptr) throw FileSystemException('chmod: out of memory', path);
  try {
    cPath.asTypedList(bytes.length + 1)
      ..setAll(0, bytes)
      ..[bytes.length] = 0;
    if (_chmod(cPath, mode) != 0) {
      throw FileSystemException('chmod ${mode.toRadixString(8)} failed', path);
    }
  } finally {
    _free(cPath);
  }
}
