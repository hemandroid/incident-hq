import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_nimbus/main.dart';
import 'package:incident_sdk/incident_sdk.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('desktop captures handled, async and framework errors', (
    tester,
  ) async {
    final startedAt = DateTime.now().toUtc();
    final received = <Map<String, dynamic>>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    unawaited(() async {
      await for (final request in server) {
        final batch = jsonDecode(await utf8.decoder.bind(request).join());
        // The on-disk queue outlives runs: ignore incidents left by earlier ones.
        received.addAll(
          (batch as List).cast<Map<String, dynamic>>().where(
                (i) => !DateTime.parse(
                  i['captured_at'] as String,
                ).isBefore(startedAt),
              ),
        );
        request.response
          ..statusCode = 200
          ..write('accepted ${batch.length}');
        await request.response.close();
      }
    }());

    appMain(
      endpoint: 'http://127.0.0.1:${server.port}/ingest',
      appToken: 'fake-token-for-tests',
      allowInsecure: true,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Report handled error'));
    // Taps run in the test's own zone, which would fail the test on the
    // unhandled error; a guarded zone is what app code is expected to use.
    await IncidentSDK.runGuarded(() => tester.tap(find.text('Async error')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Framework error'));
    await tester.pumpAndSettle();
    // The broken page throws while building; the thrown error is already
    // captured by the SDK, so only clear the tester's copy of it.
    tester.takeException();
    final back = find.byType(BackButton);
    if (back.evaluate().isNotEmpty) await tester.tap(back);

    // An async error is "zone" or "platformDispatcher" depending on where it
    // escapes; either counts.
    List<String> sources() => [
          for (final i in received)
            i['source'] == 'platformDispatcher'
                ? 'zone'
                : i['source'] as String,
        ];
    bool arrived() => const ['manual', 'zone', 'flutterError'].every(
          (s) => sources().where((x) => x == s).length == 1,
        );
    // The uploader retries on a timer, so poll instead of assuming one pass.
    final deadline = DateTime.now().add(const Duration(seconds: 60));
    while (!arrived() && DateTime.now().isBefore(deadline)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
    }

    expect(arrived(), isTrue, reason: 'got ${sources()}');
    expect(received.map((i) => i['platform']).toSet(), {'macOS'});
  });
}
