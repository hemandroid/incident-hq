/// Stands in for the compiled server engine in tests, so the CLI is tested
/// against the engine's process contract without the engine's source.
/// `--test-crash` prints the one JSON line the engine prints (a failure when
/// FAKE_ENGINE_FAIL=1); otherwise it serves `POST /ingest` on PORT.
library;

import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  if (args.contains('--test-crash')) {
    final fail = Platform.environment['FAKE_ENGINE_FAIL'] == '1';
    stdout.writeln(jsonEncode(fail
        ? {
            'ok': false,
            'message': 'Jira rejected the email or API token (HTTP 401). '
                'Check the site, email, API token and project key.',
          }
        : {
            'ok': true,
            'message':
                'Ticket filed: https://example.atlassian.net/browse/DEMO-1',
            'ticketUrl': 'https://example.atlassian.net/browse/DEMO-1',
            'slackChannel': 'C0FAKE',
            if (Platform.environment['FAKE_ENGINE_REPEAT'] case final r?)
              'repeat': r == '1',
          }));
    await stdout.flush();
    exit(fail ? 1 : 0);
  }
  final port = int.parse(Platform.environment['PORT'] ?? '8080');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  await for (final request in server) {
    final ingest =
        request.method == 'POST' && request.uri.path.endsWith('/ingest');
    await request.drain<void>();
    request.response.statusCode = ingest ? 200 : 404;
    await request.response.close();
  }
}
