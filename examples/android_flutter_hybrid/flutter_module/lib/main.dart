import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:incident_sdk/incident_sdk.dart';

/// The host app owns the configuration and passes it as entrypoint arguments:
/// endpoint, app token. One source of truth, and no second set of defines.
void main(List<String> args) {
  if (args.length != 2) {
    throw ArgumentError('Expected [endpoint, appToken] from the host app, got ${args.length} arguments.');
  }
  IncidentSDK.init(
    endpoint: args[0],
    appToken: args[1],
    // Cleartext is a debug-only opt-in for a local listener; release fails loudly in the SDK.
    allowInsecureEndpoint: kDebugMode && args[0].startsWith('http://'),
    // The native host owns freeze detection (R17): a freeze must not be filed twice.
    enableUiWatchdog: false,
  );
  runApp(const MaterialApp(title: 'Flutter module', home: _FlutterScreen()));
}

class _FlutterScreen extends StatelessWidget {
  const _FlutterScreen();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Flutter screen')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              FilledButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const _Broken()),
                ),
                child: const Text('Dart framework error'),
              ),
              FilledButton(
                onPressed: () => unawaited(
                  Future<void>(() => throw StateError('Checkout sync failed')),
                ),
                child: const Text('Dart async error'),
              ),
              FilledButton(
                onPressed: () => IncidentSDK.report(
                  StateError('Coupon service returned 500'),
                  StackTrace.current,
                ),
                child: const Text('Report handled error'),
              ),
              FilledButton(
                // Blocks the UI isolate, which shares the Android main thread with the host.
                onPressed: () => sleep(const Duration(seconds: 8)),
                child: const Text('Freeze Dart (ANR)'),
              ),
            ],
          ),
        ),
      );
}

class _Broken extends StatelessWidget {
  const _Broken();

  @override
  Widget build(BuildContext context) {
    final items = <String>['a', 'b', 'c'];
    return Scaffold(body: Center(child: Text(items[items.length + 2])));
  }
}
