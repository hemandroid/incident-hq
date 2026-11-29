/// The setup GUI's local server. The same checks, answers and generator as the
/// terminal wizard sit behind it; this file only guards the door: the page
/// holds the developer's keys, so any other web page or local user that can
/// reach the port must be turned away.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:incident_config/incident_config.dart' show constantTimeEquals;
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../checks.dart';
import '../generator.dart';
import '../product.dart';
import '../setup_answers.dart';
import '../terminal_wizard.dart' show notAskedYet;
import '../test_crash.dart';
import 'page.dart';

const _maxBodyBytes = 64 * 1024;

const _forbidden = 'This setup link is not valid. Open the link that '
    '"$productName create --ui" printed in your terminal.';
const _notFound = 'This request is not part of setup. Reload the setup page.';

class GuiServer {
  GuiServer({
    required ConnectionChecks checks,
    required ProjectGenerator generator,
    required Directory target,
    required Future<TestCrashOutcome> Function(Directory target) testCrash,
    Random? random,
  })  : _checks = checks,
        _generator = generator,
        _target = target,
        _testCrash = testCrash,
        _random = random ?? Random.secure();

  final ConnectionChecks _checks;
  final ProjectGenerator _generator;
  final Directory _target;
  final Future<TestCrashOutcome> Function(Directory target) _testCrash;
  final Random _random;

  late final HttpServer _server;
  late final String _token;
  final _done = Completer<void>();
  Future<void>? _closing;

  /// Completes once the server has stopped.
  Future<void> get done => _done.future;

  Future<Uri> start() async {
    _token = newSecretToken(_random);
    _server = await shelf_io.serve(_handle, InternetAddress.loopbackIPv4, 0);
    return Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: _server.port,
      path: '/',
      queryParameters: {'t': _token},
    );
  }

  Future<void> close() => _closing ??= _server.close().whenComplete(
        () => _done.complete(),
      );

  Future<Response> _handle(Request request) async {
    final port = _server.port;
    // A page on another origin can reach 127.0.0.1 through DNS rebinding; its
    // requests carry its own host name.
    if (!{'127.0.0.1:$port', 'localhost:$port'}
        .contains(request.headers['host'])) {
      return _json(403, {'error': _forbidden});
    }
    final isPage = request.method == 'GET' && request.url.path.isEmpty;
    final presented = isPage
        ? request.url.queryParameters['t']
        : request.headers['x-setup-token'];
    if (!_tokenMatches(presented)) return _json(403, {'error': _forbidden});
    if (isPage) {
      return Response.ok(
        setupPageHtml(
            projectName: packageNameFor(p.basename(p.absolute(_target.path)))),
        headers: {
          'content-type': 'text/html; charset=utf-8',
          'cache-control': 'no-store',
          'referrer-policy': 'no-referrer',
          'content-security-policy': "default-src 'none'; "
              "style-src 'unsafe-inline'; script-src 'unsafe-inline'; "
              "connect-src 'self'",
        },
      );
    }
    final route = request.url.path;
    if (request.method != 'POST' || !route.startsWith('api/')) {
      return _json(404, {'error': _notFound});
    }

    final body = await _readBody(request);
    if (body == null) return _json(413, {'error': 'request too large'});
    final Map<String, Object?> json;
    try {
      final decoded = body.isEmpty ? <String, Object?>{} : jsonDecode(body);
      if (decoded is! Map) throw const FormatException('not an object');
      json = decoded.cast<String, Object?>();
    } on FormatException {
      return _json(400, {'error': 'body must be a JSON object'});
    }

    try {
      switch (route) {
        case 'api/check/ai':
          return await _check(json, 'ai', _checks.ai);
        case 'api/check/jira':
          return await _check(json, 'jira', _checks.jira);
        case 'api/check/slack':
          return await _check(json, 'slack', _checks.slack);
        case 'api/generate':
          final answers = SetupAnswers.fromJson(json);
          final project = await _generator.generate(answers, _target);
          return _json(200, {
            'files': project.files,
            'dir': _target.path,
            'appToken': project.appToken,
            'snippet': appSnippet(answers, project.appToken),
          });
        case 'api/test-crash':
          final outcome = await _testCrash(_target);
          return _json(200, {
            'ok': outcome.ok,
            'ticketUrl': outcome.ticketUrl,
            'isRepeat': outcome.isRepeat,
            'message': outcome.message,
          });
        case 'api/finish':
          // After the response is out: closing first would cut it off.
          Timer.run(close);
          return _json(200, {'ok': true});
        default:
          return _json(404, {'error': _notFound});
      }
    } on StateError catch (e) {
      return _json(409, {'error': e.message});
    }
  }

  /// Steps not reached yet take the wizard's stand-ins, as in the terminal.
  /// A failure also carries [checkFixes]' advice, as the terminal prints it.
  Future<Response> _check(Map<String, Object?> json, String kind,
      Future<CheckResult> Function(SetupAnswers) check) async {
    CheckResult result;
    try {
      result = await check(SetupAnswers.fromJson({...notAskedYet, ...json}));
    } on StateError catch (e) {
      result = CheckResult.fail(e.message);
    }
    return _json(200, {
      'ok': result.ok,
      'message': result.message,
      if (!result.ok) 'fix': checkFixes[kind],
      'data': result.data,
    });
  }

  /// Null when the body is over the cap, whether declared or streamed.
  Future<String?> _readBody(Request request) async {
    final declared = request.contentLength;
    if (declared != null && declared > _maxBodyBytes) return null;
    final bytes = <int>[];
    await for (final chunk in request.read()) {
      bytes.addAll(chunk);
      if (bytes.length > _maxBodyBytes) return null;
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  bool _tokenMatches(String? presented) =>
      presented != null && constantTimeEquals(presented, _token);

  Response _json(int status, Map<String, Object?> body) => Response(
        status,
        body: jsonEncode(body),
        headers: {
          'content-type': 'application/json',
          'cache-control': 'no-store',
        },
      );
}
