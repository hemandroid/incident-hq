import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:incident_cli/src/checks.dart';
import 'package:incident_cli/src/setup_answers.dart';
import 'package:test/test.dart';

import 'support.dart';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status,
        headers: {'content-type': 'application/json'});

SetupAnswers answers({String preset = 'openai'}) {
  final a = fakeAnswers();
  return SetupAnswers.fromJson({...a.toJson(), 'aiPreset': preset});
}

void main() {
  group('ai', () {
    Future<CheckResult> run(int status, [List<http.BaseRequest>? seen]) {
      final checks = ConnectionChecks(MockClient((r) async {
        seen?.add(r);
        return http.Response('{}', status);
      }));
      return checks.ai(answers());
    }

    test('none is ok without a request', () async {
      final checks = ConnectionChecks(
          MockClient((_) async => fail('no request expected')));
      final r = await checks.ai(answers(preset: 'none'));
      expect(r.ok, isTrue);
      expect(r.message,
          'AI disabled: tickets will include a prompt to analyse by hand.');
    });

    test('200 is ok and sends the probe request', () async {
      final seen = <http.BaseRequest>[];
      final r = await run(200, seen);
      expect(r.ok, isTrue);
      expect(r.message, 'AI model answered.');
      final req = seen.single as http.Request;
      expect(req.method, 'POST');
      expect(req.url.toString(), 'https://api.openai.com/v1/chat/completions');
      expect(req.headers['Authorization'], 'Bearer fake-ai-key');
      expect(jsonDecode(req.body), {
        'model': 'fake-model',
        'messages': [
          {'role': 'user', 'content': 'Reply with OK'},
        ],
        'max_tokens': 5,
        'temperature': 0,
      });
    });

    test('custom endpoint wins over the preset', () async {
      final seen = <http.BaseRequest>[];
      final checks = ConnectionChecks(MockClient((r) async {
        seen.add(r);
        return http.Response('{}', 200);
      }));
      final a = fakeAnswers(aiEndpoint: 'https://llm.example.com/v1/chat');
      await checks.ai(a);
      expect(seen.single.url.toString(), 'https://llm.example.com/v1/chat');
    });

    test('statuses map to messages', () async {
      expect((await run(401)).message, 'AI key rejected (HTTP 401).');
      expect((await run(403)).message, 'AI key rejected (HTTP 403).');
      expect((await run(404)).message,
          'Model "fake-model" or endpoint not found (HTTP 404).');
      final other = await run(500);
      expect(other.ok, isFalse);
      expect(other.message, 'AI endpoint returned HTTP 500.');
    });

    test('socket error names the host', () async {
      final checks = ConnectionChecks(
          MockClient((_) async => throw const SocketException('down')));
      final r = await checks.ai(answers(preset: 'groq'));
      expect(r.ok, isFalse);
      expect(r.message, 'Cannot reach api.groq.com.');
    });

    test('a stalled endpoint times out', () async {
      final checks = ConnectionChecks(
          MockClient((_) => Completer<http.Response>().future),
          timeout: const Duration(milliseconds: 20));
      final r = await checks.ai(answers(preset: 'groq'));
      expect(r.message, 'Cannot reach api.groq.com.');
    });

    test('TLS failure names the host', () async {
      final checks = ConnectionChecks(
          MockClient((_) async => throw const HandshakeException('bad cert')));
      final r = await checks.ai(answers(preset: 'groq'));
      expect(r.message, 'Cannot reach api.groq.com.');
    });

    test('an unexpected error fails the check instead of throwing', () async {
      final checks =
          ConnectionChecks(MockClient((_) async => throw StateError('boom')));
      final r = await checks.ai(answers(preset: 'groq'));
      expect(r.ok, isFalse);
      expect(r.message, 'Check failed for api.groq.com: Bad state: boom.');
    });

    test('an endpoint that is not an http(s) URL fails without a request',
        () async {
      final checks = ConnectionChecks(
          MockClient((_) async => fail('no request expected')));
      for (final endpoint in ['http://[bad', 'llm.example.com/v1']) {
        final r = await checks.ai(fakeAnswers(aiEndpoint: endpoint));
        expect(r.ok, isFalse);
        expect(r.message, 'AI endpoint $endpoint is not an http(s) URL.');
      }
    });

    test('custom preset without an endpoint fails', () async {
      final checks = ConnectionChecks(
          MockClient((_) async => fail('no request expected')));
      final r = await checks.ai(answers(preset: 'custom'));
      expect(r.ok, isFalse);
      expect(r.message, 'AI endpoint not set.');
    });
  });

  group('jira', () {
    const projectPath =
        '/ex/jira/0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0/rest/api/3/project/ACME';
    Future<CheckResult> run({
      http.Response? tenant,
      http.Response? project,
      List<http.BaseRequest>? seen,
    }) {
      final checks = ConnectionChecks(MockClient((r) async {
        seen?.add(r);
        if (r.url.host == 'example.atlassian.net') {
          return tenant ??
              json({'cloudId': '0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0'});
        }
        expect(r.url.path, projectPath);
        return project ?? json({'issueTypes': []});
      }));
      return checks.jira(fakeAnswers());
    }

    test('ok returns the cloud id and uses Basic auth', () async {
      final seen = <http.BaseRequest>[];
      final r = await run(
          seen: seen,
          project: json({
            'issueTypes': [
              {'name': 'Task'},
              {'name': 'Bug'},
            ],
          }));
      expect(r.ok, isTrue);
      expect(r.message, 'Project ACME found, Bug issue type available.');
      expect(r.data['cloudId'], '0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0');
      expect(seen.first.url.toString(),
          'https://example.atlassian.net/_edge/tenant_info');
      expect(seen.last.headers['Authorization'],
          'Basic ${base64Encode(utf8.encode('dev@example.com:fake-token'))}');
    });

    test('missing issue type fails', () async {
      final r = await run(
          project: json({
        'issueTypes': [
          {'name': 'Task'},
        ],
      }));
      expect(r.ok, isFalse);
      expect(r.message, 'Project ACME has no "Bug" issue type.');
    });

    test('unknown site fails on status or missing cloud id', () async {
      const msg = 'Jira site example.atlassian.net not found.';
      expect((await run(tenant: http.Response('', 404))).message, msg);
      expect((await run(tenant: json({'other': 1}))).message, msg);
    });

    test('401 and 404 map to messages', () async {
      expect((await run(project: http.Response('', 401))).message,
          'Jira email or API token rejected.');
      expect((await run(project: http.Response('', 404))).message,
          'Project ACME not found, or this account cannot see it.');
      expect((await run(project: http.Response('', 500))).message,
          'Jira returned HTTP 500.');
    });

    test('network failure on the project call names api.atlassian.com',
        () async {
      final checks = ConnectionChecks(MockClient((r) async {
        if (r.url.host == 'example.atlassian.net') {
          return json({'cloudId': '0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0'});
        }
        throw const SocketException('down');
      }));
      expect((await checks.jira(fakeAnswers())).message,
          'Cannot reach api.atlassian.com.');
    });

    test('a non-JSON body fails instead of throwing', () async {
      final r = await run(tenant: http.Response('<html>', 200));
      expect(r.ok, isFalse);
      expect(r.message, contains('example.atlassian.net'));
    });

    test('a JSON body that is not an object fails instead of throwing',
        () async {
      final r = await run(tenant: json([1]));
      expect(r.message,
          'example.atlassian.net sent an answer setup could not read.');
    });

    test(
        'a cloud id that is not id-shaped is refused before the '
        'credentialed call', () async {
      for (final cloudId in ['../..', 'x/y?z']) {
        final seen = <http.BaseRequest>[];
        final r = await run(tenant: json({'cloudId': cloudId}), seen: seen);
        expect(r.message, 'Jira site example.atlassian.net not found.');
        expect(seen, hasLength(1));
      }
    });
  });

  group('slack', () {
    Future<CheckResult> run(Map<String, Object?> auth,
        [Map<String, Object?>? info, List<http.BaseRequest>? seen]) {
      final checks = ConnectionChecks(MockClient((r) async {
        seen?.add(r);
        if (r.url.path == '/api/auth.test') return json(auth);
        return json(info ?? fail('conversations.info not expected'));
      }));
      return checks.slack(fakeAnswers());
    }

    const authOk = {'ok': true, 'user': 'incidentbot'};

    test('bad token fails without a second call', () async {
      for (final error in ['invalid_auth', 'not_authed']) {
        final r = await run({'ok': false, 'error': error});
        expect(r.ok, isFalse);
        expect(r.message, 'Slack bot token rejected.');
      }
      final other = await run({'ok': false, 'error': 'ratelimited'});
      expect(other.message, 'Slack auth.test failed: ratelimited.');
    });

    test('member is ok and requests are as specified', () async {
      final seen = <http.BaseRequest>[];
      final r = await run(
          authOk,
          {
            'ok': true,
            'channel': {'is_member': true},
          },
          seen);
      expect(r.ok, isTrue);
      expect(r.message, 'Bot is in the channel.');
      expect(seen.first.method, 'POST');
      expect(seen.first.url.toString(), 'https://slack.com/api/auth.test');
      expect(seen.last.method, 'GET');
      expect(seen.last.url.toString(),
          'https://slack.com/api/conversations.info?channel=C0FAKE');
      expect(seen.last.headers['Authorization'], 'Bearer fake-slack-token');
    });

    test('non-member asks for an invite', () async {
      final r = await run(authOk, {
        'ok': true,
        'channel': {'is_member': false},
      });
      expect(r.ok, isFalse);
      expect(r.message, 'Invite the bot to the channel: /invite @incidentbot');
    });

    test('channel errors', () async {
      final missing =
          await run(authOk, {'ok': false, 'error': 'channel_not_found'});
      expect(missing.ok, isFalse);
      expect(missing.message, 'Channel C0FAKE not found.');

      final scope = await run(authOk, {'ok': false, 'error': 'missing_scope'});
      expect(scope.ok, isTrue);
      expect(
          scope.message,
          'Token works. Add the channels:read scope to let setup confirm the '
          'bot is in the channel.');

      final other = await run(authOk, {'ok': false, 'error': 'boom'});
      expect(other.ok, isFalse);
      expect(other.message, 'Slack conversations.info failed: boom.');
    });

    test('socket error names slack.com', () async {
      final checks = ConnectionChecks(
          MockClient((_) async => throw const SocketException('down')));
      expect((await checks.slack(fakeAnswers())).message,
          'Cannot reach slack.com.');
    });
  });
}
