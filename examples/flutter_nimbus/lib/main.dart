import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:incident_sdk/incident_sdk.dart';

import 'chaos/native_chaos.dart';

// COMMIT_SHA and APP_VERSION are read by the SDK itself (BuildIdentity).
const _endpoint = String.fromEnvironment('INCIDENT_ENDPOINT');
const _appToken = String.fromEnvironment('INCIDENT_APP_TOKEN');
// Cleartext stays an explicit, debug-only opt-in so a release build with an
// http:// endpoint fails loudly in the SDK instead of leaking the token.
const _allowInsecure =
    kDebugMode && bool.fromEnvironment('INCIDENT_ALLOW_INSECURE');
const _stall = Duration(seconds: 5);

void main() => appMain(
      endpoint: _endpoint,
      appToken: _appToken,
      allowInsecure: _allowInsecure,
    );

/// Separate from [main] so a test can point the app at a local server.
/// An empty [endpoint] leaves the SDK off.
void appMain({
  required String endpoint,
  required String appToken,
  bool allowInsecure = false,
}) {
  if (endpoint.isNotEmpty) {
    IncidentSDK.init(
      endpoint: endpoint,
      appToken: appToken,
      uiWatchdogThreshold: _stall,
      allowInsecureEndpoint: allowInsecure,
    );
  }
  runApp(const NimbusApp());
}

class NimbusApp extends StatelessWidget {
  const NimbusApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Nimbus chaos',
        theme: ThemeData(colorSchemeSeed: Colors.indigo),
        home: const ChaosScreen(),
      );
}

class ChaosScreen extends StatelessWidget {
  const ChaosScreen({super.key});

  void _crumb(String message) {
    if (IncidentSDK.isInitialized) IncidentSDK.log(message);
  }

  Widget _chaos(String label, VoidCallback onPressed) =>
      FilledButton(onPressed: onPressed, child: Text(label));

  Widget _native(String label, String crumb, Future<void> Function() trigger) =>
      _chaos(label, () {
        _crumb(crumb);
        unawaited(trigger());
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nimbus chaos')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (!IncidentSDK.isInitialized)
                const Text(
                  'SDK not configured',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.orange),
                ),
              _chaos('Framework error', () {
                _crumb('chaos: framework error');
                Navigator.of(
                  context,
                ).push(
                    MaterialPageRoute<void>(builder: (_) => const _Broken()));
              }),
              _chaos('Async error', () {
                _crumb('chaos: async error');
                unawaited(
                  Future<void>(() => throw StateError('Checkout sync failed')),
                );
              }),
              _chaos('Freeze UI', () {
                _crumb('chaos: freeze ui');
                final end = DateTime.now().add(
                  _stall + const Duration(seconds: 1),
                );
                while (DateTime.now().isBefore(end)) {}
              }),
              _chaos('Report handled error', () {
                _crumb('chaos: handled error');
                IncidentSDK.report(
                  StateError('Coupon service returned 500'),
                  StackTrace.current,
                );
              }),
              if (defaultTargetPlatform == TargetPlatform.android ||
                  defaultTargetPlatform == TargetPlatform.iOS) ...[
                Text(
                  defaultTargetPlatform == TargetPlatform.android
                      ? 'Native (Android)'
                      : 'Native (iOS)',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                _native(
                  'Crash main thread',
                  'chaos: native main crash',
                  NativeChaos.crashMain,
                ),
                _native(
                  'Crash background thread',
                  'chaos: native background crash',
                  NativeChaos.crashBackground,
                ),
                _native(
                  'Freeze main thread (ANR)',
                  'chaos: native freeze',
                  NativeChaos.freezeMain,
                ),
                _native(
                  'C crash via FFI (null pointer)',
                  'chaos: ffi null pointer',
                  () async => NativeChaos.crashNativeC(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Broken extends StatelessWidget {
  const _Broken();

  @override
  Widget build(BuildContext context) {
    final items = <String>['a', 'b', 'c'];
    return Scaffold(body: Center(child: Text(items[items.length + 2])));
  }
}
