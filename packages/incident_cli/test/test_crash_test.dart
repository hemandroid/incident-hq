import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:incident_cli/src/product.dart';
import 'package:incident_cli/src/test_crash.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('sampleIncident is in the wire format and marked safe to delete', () {
    final at = DateTime.utc(2026, 11, 28);
    final i = sampleIncident(now: at);
    expect(i['id'], 'test-${at.millisecondsSinceEpoch}');
    expect(i['captured_at'], '2026-11-28T00:00:00.000Z');
    expect(i['error'], 'Test crash from $productName setup. Safe to delete.');
    expect([i['schema'], i['runtime'], i['source']], [1, 'dart', 'manual']);
    expect('#'.allMatches(i['stack_trace'] as String).length, 3);
    expect([i['app_version'], i['commit_sha'], i['platform']],
        ['0.0.0-test', 'test', 'test']);
  });

  group('remote', () {
    final url = Uri.parse('https://example.com/ingest');

    test('200 is accepted, with the bearer token and a parseable body',
        () async {
      late http.Request seen;
      final outcome = await sendRemoteTestCrash(url, 'fake-app-token',
          client: MockClient((r) async {
        seen = r;
        return http.Response('accepted 1', 200);
      }));
      expect(outcome.ok, isTrue);
      expect(outcome.message,
          'Accepted. The ticket and Slack message arrive within a minute.');
      expect(seen.headers['authorization'], 'Bearer fake-app-token');
      final sent = jsonDecode(seen.body) as Map<String, Object?>;
      expect(sent['error'], startsWith('Test crash from'));
    });

    test('401 says the token was rejected', () async {
      final outcome = await sendRemoteTestCrash(url, 'x',
          client: MockClient((_) async => http.Response('no', 401)));
      expect(outcome.ok, isFalse);
      expect(outcome.message, 'App token rejected.');
    });

    test('another status names the code', () async {
      final outcome = await sendRemoteTestCrash(url, 'x',
          client: MockClient((_) async => http.Response('', 503)));
      expect(outcome.message, 'Server returned HTTP 503.');
    });

    test('a socket error says the host is unreachable', () async {
      final outcome = await sendRemoteTestCrash(url, 'x',
          client: MockClient((_) async => throw const SocketException('down')));
      expect(outcome.ok, isFalse);
      expect(outcome.message, 'Cannot reach example.com.');
    });
  });

  group('local', () {
    late Directory tmp;
    late String fake;
    setUpAll(() async {
      tmp = Directory.systemTemp.createTempSync('test_crash_local');
      fake = await compileFakeEngine(tmp);
    });
    tearDownAll(() => tmp.deleteSync(recursive: true));

    test('runs the engine and reports its ticket', () async {
      final outcome =
          await sendLocalTestCrash(tmp, env: {'INCIDENT_ENGINE_BINARY': fake});
      expect(outcome.ok, isTrue);
      expect(outcome.ticketUrl, 'https://example.atlassian.net/browse/DEMO-1');
      expect(outcome.message, 'Ticket filed: ${outcome.ticketUrl}');
    });

    test('no engine is a failure that says how to get one', () async {
      final outcome = await sendLocalTestCrash(tmp, env: {});
      expect(outcome.ok, isFalse);
      expect(
          outcome.message,
          startsWith(
              'The server engine is not installed. Run incident engine fetch'));
    });
  });
}
