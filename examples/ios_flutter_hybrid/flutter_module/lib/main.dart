import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:incident_sdk/incident_sdk.dart';

/// The host app owns the configuration and passes it as entrypoint arguments:
/// endpoint, app token, and optionally a failure to trigger (for verification).
void main(List<String> args) {
  if (args.length < 2) {
    throw ArgumentError('Expected [endpoint, appToken] from the host app, got ${args.length} arguments.');
  }
  IncidentSDK.init(
    endpoint: args[0],
    appToken: args[1],
    allowInsecureEndpoint: kDebugMode && args[0].startsWith('http://'),
    // The native host owns freeze detection: a freeze must not be filed twice.
    enableUiWatchdog: false,
  );
  runApp(MaterialApp(title: 'Flutter module', home: _FlutterScreen(trigger: args.length > 2 ? args[2] : null)));
}

class _FlutterScreen extends StatefulWidget {
  const _FlutterScreen({this.trigger});
  final String? trigger;
  @override
  State<_FlutterScreen> createState() => _FlutterScreenState();
}

class _FlutterScreenState extends State<_FlutterScreen> {
  late final Map<String, VoidCallback> _actions = {
    'dartFramework': () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const _Broken())),
    'dartAsync': () => unawaited(Future<void>(() => throw StateError('Checkout sync failed'))),
    'dartHandled': () => IncidentSDK.report(StateError('Coupon service returned 500'), StackTrace.current),
    // Blocks the UI isolate, which runs on the host's main thread.
    'dartFreeze': () => sleep(const Duration(seconds: 8)),
  };

  @override
  void initState() {
    super.initState();
    final trigger = widget.trigger;
    if (trigger != null) WidgetsBinding.instance.addPostFrameCallback((_) => _actions[trigger]?.call());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Flutter screen')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              FilledButton(onPressed: _actions['dartFramework'], child: const Text('Dart framework error')),
              FilledButton(onPressed: _actions['dartAsync'], child: const Text('Dart async error')),
              FilledButton(onPressed: _actions['dartHandled'], child: const Text('Report handled error')),
              FilledButton(onPressed: _actions['dartFreeze'], child: const Text('Freeze the UI')),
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
