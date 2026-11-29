import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:http/http.dart' as http;

import '../product.dart';
import '../server_settings.dart';
import '../test_crash.dart';

/// Sends one sample crash, either through the engine on this machine or
/// through the deployed server's front door.
class TestCrashCommand extends Command<int> {
  TestCrashCommand(this._client, {StringSink? out, Map<String, String>? env})
      : _out = out ?? stdout,
        _env = env {
    argParser
      ..addOption('dir',
          defaultsTo: '.', help: 'The server folder holding config.yaml/.env.')
      ..addOption('url',
          help: 'Ingest URL of a deployed server (default: run locally).');
  }

  final http.Client _client;
  final StringSink _out;
  final Map<String, String>? _env;

  @override
  final name = 'test-crash';
  @override
  String get description =>
      'Send a sample crash to check the ticket and Slack message.';

  @override
  Future<int> run() async {
    final dir = argResults!['dir'] as String;
    final rawUrl = argResults!['url'] as String?;
    final url = rawUrl == null ? null : Uri.tryParse(rawUrl);
    if (rawUrl != null &&
        (url == null ||
            !{'http', 'https'}.contains(url.scheme) ||
            url.host.isEmpty)) {
      usageException('--url must be an http(s) address like '
          'https://example.com/ingest.');
    }

    final TestCrashOutcome outcome;
    try {
      if (url == null) {
        outcome = await sendLocalTestCrash(Directory(dir), env: _env);
      } else {
        final settings = loadServerSettings(dir);
        final token = settings['INGEST_APP_TOKEN']?.trim();
        if (token == null || token.isEmpty) {
          throw StateError('INGEST_APP_TOKEN is missing in $dir. '
              'Run `$productName create` first.');
        }
        outcome = await sendRemoteTestCrash(url, token, client: _client);
      }
    } on StateError catch (e) {
      _out.writeln('✗ ${e.message}');
      return 1;
    }
    _out.writeln('${outcome.ok ? '✓' : '✗'} ${outcome.message}');
    return outcome.ok ? 0 : 1;
  }
}
