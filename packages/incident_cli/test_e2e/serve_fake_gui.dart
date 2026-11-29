/// Serves the real setup GUI for the Playwright smoke test:
/// `dart run test_e2e/serve_fake_gui.dart`, from packages/incident_cli.
/// The real [ConnectionChecks] talk to fake AI, Jira and Slack servers on
/// 127.0.0.1, and the test crash runs the fake engine binary. Prints `URL=` and `TARGET=` lines,
/// exits 0 on finish. Nothing here leaves the machine.
library;

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:incident_cli/src/checks.dart';
import 'package:incident_cli/src/generator.dart';
import 'package:incident_cli/src/gui/gui_server.dart';
import 'package:incident_cli/src/setup_answers.dart';
import 'package:incident_cli/src/test_crash.dart';

import '../test/support.dart';

/// The real Jira check only accepts a cloudId shaped like an id.
const _cloudId = '11111111-2222-3333-4444-555555555555';

/// A loopback JSON server answering each request with [answer].
Future<HttpServer> _fake((int, Object) Function(HttpRequest) answer) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final (status, body) = answer(request);
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    await request.response.close();
  });
  return server;
}

/// Sends each request for a known host to its fake server instead; any other
/// host fails, so a check can never reach the real network.
class _LoopbackClient extends http.BaseClient {
  _LoopbackClient(this._ports);

  final Map<String, int> _ports;
  final _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final port = _ports[request.url.host];
    if (port == null) throw StateError('no fake for ${request.url.host}');
    // ConnectionChecks only sends plain get/post requests.
    final r = request as http.Request;
    return _inner.send(http.Request(
        r.method, r.url.replace(scheme: 'http', host: '127.0.0.1', port: port))
      ..headers.addAll(r.headers)
      ..bodyBytes = r.bodyBytes);
  }

  @override
  void close() => _inner.close();
}

Future<void> main() async {
  // Lets the test prove it really reads the result of the AI step.
  final failAi = Platform.environment['FAKE_AI_FAIL'] == '1';
  final ai = await _fake((_) => failAi ? (401, {}) : (200, {'choices': []}));
  final jira = await _fake((r) => r.uri.path == '/_edge/tenant_info'
      ? (200, {'cloudId': _cloudId})
      : (
          200,
          {
            'issueTypes': [
              {'name': SetupAnswers.defaultJiraIssueType}
            ]
          }
        ));
  final slack = await _fake((r) => r.uri.path == '/api/auth.test'
      ? (200, {'ok': true, 'user': 'incident'})
      : (
          200,
          {
            'ok': true,
            'channel': {'is_member': true}
          }
        ));
  final client = _LoopbackClient({
    'api.groq.com': ai.port,
    'example.atlassian.net': jira.port,
    'api.atlassian.com': jira.port,
    'slack.com': slack.port,
  });

  final scratch = Directory.systemTemp.createTempSync('incident_gui_e2e');
  final target = Directory('${scratch.path}/acme_server');
  final engine = await compileFakeEngine(scratch);
  final server = GuiServer(
    checks: ConnectionChecks(client),
    generator: ProjectGenerator(),
    target: target,
    testCrash: (project) =>
        sendLocalTestCrash(project, env: {'INCIDENT_ENGINE_BINARY': engine}),
  );
  final url = await server.start();
  stdout.writeln('URL=$url');
  stdout.writeln('TARGET=${target.path}');
  await server.done;
  client.close();
  for (final fake in [ai, jira, slack]) {
    await fake.close(force: true);
  }
}
