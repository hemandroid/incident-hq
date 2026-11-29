import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'engine.dart';
import 'product.dart';

/// What a test crash did, in words the terminal can print as-is.
class TestCrashOutcome {
  const TestCrashOutcome.ok(this.message,
      {this.ticketUrl, this.slackChannel, this.isRepeat = false})
      : ok = true;
  const TestCrashOutcome.fail(this.message)
      : ok = false,
        ticketUrl = null,
        slackChannel = null,
        isRepeat = false;

  final bool ok;
  final String? ticketUrl;
  final String? slackChannel;
  final bool isRepeat;
  final String message;
}

/// One sample incident in the wire format the server reads, clearly marked
/// as safe to delete.
Map<String, Object?> sampleIncident({DateTime? now}) {
  final at = now ?? DateTime.now();
  return {
    'id': 'test-${at.millisecondsSinceEpoch}',
    'schema': 1,
    'runtime': 'dart',
    'captured_at': at.toUtc().toIso8601String(),
    'source': 'manual',
    'error': 'Test crash from $productName setup. Safe to delete.',
    'stack_trace': '#0      CartController.checkout (package:demo/cart.dart:42:7)\n'
        '#1      CartPage.build.<anonymous closure> (package:demo/cart_page.dart:18:21)\n'
        '#2      main (package:demo/main.dart:9:3)\n',
    'app_version': '0.0.0-test',
    'commit_sha': 'test',
    'platform': 'test',
    'context': <String, Object?>{},
  };
}

/// Runs the project's own engine on this machine, so the developer's Jira,
/// Slack and AI settings are exercised without deploying anything. A missing
/// engine is a failed outcome that says how to get one.
Future<TestCrashOutcome> sendLocalTestCrash(Directory project,
    {Map<String, String>? env}) async {
  final File binary;
  try {
    binary = Engine.locate(project, env: env);
  } on EngineMissing catch (e) {
    return TestCrashOutcome.fail(e.message);
  }
  return Engine.testCrash(binary, project);
}

/// Posts through the deployed server's front door, exactly as an app would.
Future<TestCrashOutcome> sendRemoteTestCrash(Uri ingestUrl, String appToken,
    {http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    final response = await c
        .post(
          ingestUrl,
          headers: {
            'authorization': 'Bearer $appToken',
            'content-type': 'application/json',
          },
          body: jsonEncode(sampleIncident()),
        )
        .timeout(const Duration(seconds: 20));
    return switch (response.statusCode) {
      200 => const TestCrashOutcome.ok(
          'Accepted. The ticket and Slack message arrive within a minute.'),
      401 => const TestCrashOutcome.fail('App token rejected.'),
      final code => TestCrashOutcome.fail('Server returned HTTP $code.'),
    };
  } on Exception {
    // Socket error, http.ClientException or the timeout: all mean no answer.
    return TestCrashOutcome.fail('Cannot reach ${ingestUrl.host}.');
  } finally {
    if (client == null) c.close();
  }
}
