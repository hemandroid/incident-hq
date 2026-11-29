import 'dart:ffi';

import 'package:flutter/services.dart';

/// Triggers real native failures (JVM or Swift) so the platform layers of the
/// SDK have something to capture. The handlers live in MainActivity.kt and
/// AppDelegate.swift.
class NativeChaos {
  static const _channel = MethodChannel('nimbus/chaos');

  /// Fails on the main thread, outside the channel call, so the app dies.
  static Future<void> crashMain() => _channel.invokeMethod<void>('crashMain');

  /// Fails on a named background thread.
  static Future<void> crashBackground() =>
      _channel.invokeMethod<void>('crashBackground');

  /// Blocks the main thread for 8 s: a hang, not a crash.
  static Future<void> freezeMain() => _channel.invokeMethod<void>('freezeMain');

  /// Writes through a null pointer in C (libnimbus_chaos.so): a SIGSEGV that
  /// only the NDK capture layer can report.
  static void crashNativeC() => DynamicLibrary.open('libnimbus_chaos.so')
      .lookupFunction<Void Function(), void Function()>('nimbus_crash_null')();
}
