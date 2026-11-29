import 'dart:convert';
import 'dart:io';

import 'package:incident_cli/src/checks.dart';
import 'package:incident_cli/src/generator.dart';
import 'package:incident_cli/src/gui/gui_server.dart';
import 'package:incident_cli/src/product.dart';
import 'package:incident_cli/src/test_crash.dart';
import 'package:test/test.dart';

import 'support.dart';

const _elementIds = [
  'project-name',
  'base-path',
  'ingest-path',
  'port',
  'ai-preset',
  'ai-model',
  'ai-key',
  'ai-endpoint',
  'test-ai',
  'ai-result',
  'jira-site',
  'jira-email',
  'jira-token',
  'jira-project',
  'jira-issue-type',
  'jira-assignee',
  'test-jira',
  'jira-result',
  'slack-token',
  'slack-channel',
  'test-slack',
  'slack-result',
  'deploy-target',
  'generate',
  'generate-result',
  'app-snippet',
  'test-crash',
  'test-crash-result',
  'finish',
  'next',
  'back',
  'pipeline',
  'stepper',
  'activity',
  'log',
  'cards',
];

void main() {
  late Directory tmp;
  late Directory target;
  late FakeChecks checks;
  late GuiServer server;
  late Uri url;
  late String token;
  final client = HttpClient();

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('gui_test');
    target = Directory('${tmp.path}/acme_server');
    checks = FakeChecks(
        slackResult: const CheckResult.fail('Slack bot token rejected.'));
    server = GuiServer(
      checks: checks,
      generator: ProjectGenerator(),
      target: target,
      testCrash: (_) async =>
          const TestCrashOutcome.ok('Ticket filed: x', ticketUrl: 'x'),
    );
    url = await server.start();
    token = url.queryParameters['t']!;
  });

  tearDown(() async {
    await server.close();
    tmp.deleteSync(recursive: true);
  });

  Future<(int, String)> send(
    String method,
    String path, {
    String? withToken,
    String? host,
    Object? body,
    bool tokenInQuery = false,
  }) async {
    final t = withToken ?? token;
    final uri = url.replace(
        path: path, queryParameters: tokenInQuery ? {'t': t} : null);
    final request = await client.openUrl(method, uri);
    if (!tokenInQuery) request.headers.set('X-Setup-Token', t);
    if (host != null) request.headers.host = host;
    if (body != null) {
      request.write(body is String ? body : jsonEncode(body));
    }
    final response = await request.close();
    return (response.statusCode, await utf8.decodeStream(response));
  }

  test('binds loopback with a 43-character token', () {
    expect(url.host, '127.0.0.1');
    expect(token, hasLength(43));
  });

  test('page needs the token and holds every element id', () async {
    expect((await send('GET', '/', withToken: 'wrong', tokenInQuery: true)).$1,
        403);
    final (status, html) = await send('GET', '/', tokenInQuery: true);
    expect(status, 200);
    for (final id in _elementIds) {
      expect(html, contains('id="$id"'), reason: id);
    }
    expect(html,
        contains('<title>Set up your $productDisplayName server</title>'));
  });

  test('page is self-contained, themed and respects reduced motion', () async {
    final (_, html) = await send('GET', '/', tokenInQuery: true);
    // The CSP allows nothing but inline code and the local API.
    expect(html, isNot(contains(RegExp(r'(src|href)="https?:'))));
    expect(html, isNot(contains('@import')));
    expect(html, contains('prefers-color-scheme: dark'));
    expect(html, contains('prefers-reduced-motion'));
  });

  test('API rejects a wrong token and a query-string token', () async {
    expect((await send('POST', '/api/check/ai', withToken: 'wrong')).$1, 403);
    expect((await send('POST', '/api/check/ai', tokenInQuery: true)).$1, 403);
  });

  test('a foreign Host header is refused', () async {
    expect((await send('GET', '/', tokenInQuery: true, host: 'evil.test')).$1,
        403);
    expect((await send('POST', '/api/check/ai', host: 'evil.test')).$1, 403);
  });

  test('a body over 64 KB is refused', () async {
    final (status, _) =
        await send('POST', '/api/check/ai', body: 'x' * (70 * 1024));
    expect(status, 413);
  });

  test('a body that is not a JSON object is a 400', () async {
    expect((await send('POST', '/api/check/ai', body: '[1]')).$1, 400);
  });

  test('check routes return the check result and fill in unasked steps',
      () async {
    final (status, body) = await send('POST', '/api/check/jira', body: {
      'projectName': 'acme_server',
      'aiPreset': 'none',
      'jiraSite': 'example.atlassian.net',
      'jiraEmail': 'dev@example.com',
      'jiraApiToken': 'fake-token',
      'jiraProjectKey': 'ACME'
    });
    expect(status, 200);
    expect(jsonDecode(body), {
      'ok': true,
      'message': 'jira ok',
      'data': {'cloudId': 'fake-cloud-id'},
    });
    expect(checks.jiraSeen.single.jiraSite, 'example.atlassian.net');

    final (_, failed) = await send('POST', '/api/check/slack',
        body: {'projectName': 'acme_server', 'aiPreset': 'none'});
    expect(jsonDecode(failed)['ok'], false);
    // A failure carries the same fix text the terminal prints.
    expect(jsonDecode(failed)['fix'], checkFixes['slack']);
  });

  test('a check on malformed answers fails with the reason, not an error',
      () async {
    final (status, body) = await send('POST', '/api/check/jira',
        body: {'projectName': 'a', 'aiPreset': 'none', 'jiraSite': 'a b'});
    expect(status, 200);
    expect(jsonDecode(body)['ok'], false);
    expect(jsonDecode(body)['message'], contains('jiraSite'));
  });

  test('generate writes the project once; the second call is a 409', () async {
    final answers = fakeAnswers().toJson();
    final (status, body) = await send('POST', '/api/generate', body: answers);
    expect(status, 200);
    final json = jsonDecode(body) as Map;
    expect(json['appToken'], hasLength(43));
    expect(json['files'], contains('config.yaml'));
    expect(json['snippet'], contains(json['appToken']));
    expect(File('${target.path}/config.yaml').existsSync(), isTrue);
    if (!Platform.isWindows) {
      expect(File('${target.path}/.env').statSync().mode & 0x1ff, 384);
    }

    final (again, error) = await send('POST', '/api/generate', body: answers);
    expect(again, 409);
    expect(jsonDecode(error)['error'], contains('not empty'));
  });

  test('generate without the Jira cloud id is a 409', () async {
    final (status, _) = await send('POST', '/api/generate',
        body: fakeAnswers(jiraCloudId: null).toJson());
    expect(status, 409);
  });

  test('test-crash reports the outcome', () async {
    final (status, body) = await send('POST', '/api/test-crash');
    expect(status, 200);
    expect(jsonDecode(body), containsPair('ticketUrl', 'x'));
  });

  test('finish stops the server', () async {
    final (status, _) = await send('POST', '/api/finish');
    expect(status, 200);
    await server.done;
    await expectLater(
        HttpClient().getUrl(url), throwsA(isA<SocketException>()));
  });
}
