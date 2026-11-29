import 'package:flutter/services.dart';

/// Starts the native layer (JVM crashes and ANRs on Android, Swift crashes
/// and hangs on iOS and macOS, C/C++ crashes on Linux) from Dart.
class NativeBridge {
  NativeBridge({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('dev.incident/native');

  final MethodChannel _channel;

  /// Why the native layer did not start, or null when it did or when no
  /// plugin is linked (a pure-Dart host). Never throws: Dart capture must keep
  /// working without it, but a refusal (for example an endpoint the native
  /// side rejects) must reach the caller instead of vanishing.
  Future<String?> init({
    required String endpoint,
    required String appToken,
    required String appVersion,
    required String commitSha,
    required bool uiWatchdog,
  }) async {
    try {
      final started = await _channel.invokeMethod<bool>('init', {
        'endpoint': endpoint,
        'appToken': appToken,
        'appVersion': appVersion,
        'commitSha': commitSha,
        'uiWatchdog': uiWatchdog,
      });
      return started == true ? null : 'native init returned $started';
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      return '${e.code}: ${e.message}';
    }
  }
}
