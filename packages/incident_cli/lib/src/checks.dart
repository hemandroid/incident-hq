/// Live checks of the developer's AI model, Jira and Slack settings, so a
/// wrong key or a bot outside the channel is found at setup, not at the first
/// production crash.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:incident_config/incident_config.dart'
    show aiPresetEndpoints, basicAuth;

import 'setup_answers.dart';

class CheckResult {
  const CheckResult.ok(this.message, [this.data = const {}]) : ok = true;
  const CheckResult.fail(this.message)
      : ok = false,
        data = const {};

  final bool ok;
  final String message;

  /// Facts learned on the way that setup can store, e.g. Jira's `cloudId`.
  final Map<String, String> data;
}

/// What to look at when a check fails, by check name; the terminal wizard and
/// the setup page both print it after the failure message.
const checkFixes = {
  'ai': 'Check the provider, model name and key.',
  'jira': 'Check the site, email, API token and project key.',
  'slack': 'Check the bot token and invite the bot to the channel.',
};

/// Every method returns a result and never throws: the wizard and the GUI
/// show [CheckResult.message] to a developer as is.
class ConnectionChecks {
  ConnectionChecks(http.Client client,
      {Duration timeout = const Duration(seconds: 20)})
      : _client = client,
        _timeout = timeout;

  final http.Client _client;

  /// Bounds a whole check, so a stalled host cannot hang setup.
  final Duration _timeout;

  Future<CheckResult> ai(SetupAnswers a) async {
    if (a.aiPreset == 'none') {
      return const CheckResult.ok(
          'AI disabled: tickets will include a prompt to analyse by hand.');
    }
    final endpoint = a.aiEndpoint ?? aiPresetEndpoints[a.aiPreset];
    if (endpoint == null) return const CheckResult.fail('AI endpoint not set.');
    final url = Uri.tryParse(endpoint);
    // A schemeless or malformed value would make the http client throw
    // instead of failing the check.
    if (url == null ||
        (url.scheme != 'http' && url.scheme != 'https') ||
        url.host.isEmpty) {
      return CheckResult.fail('AI endpoint $endpoint is not an http(s) URL.');
    }
    return _guard(() => url.host, () async {
      final response = await _client.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          if (a.aiApiKey != null) 'Authorization': 'Bearer ${a.aiApiKey}',
        },
        body: jsonEncode({
          'model': a.aiModel,
          'messages': [
            {'role': 'user', 'content': 'Reply with OK'},
          ],
          'max_tokens': 5,
          'temperature': 0,
        }),
      );
      final code = response.statusCode;
      return switch (code) {
        200 => const CheckResult.ok('AI model answered.'),
        401 || 403 => CheckResult.fail('AI key rejected (HTTP $code).'),
        404 => CheckResult.fail(
            'Model "${a.aiModel}" or endpoint not found (HTTP 404).'),
        _ => CheckResult.fail('AI endpoint returned HTTP $code.'),
      };
    });
  }

  Future<CheckResult> jira(SetupAnswers a) async {
    final site = a.jiraSite;
    final notFound = CheckResult.fail('Jira site $site not found.');
    // Names the host being called when a network error strikes.
    var host = site;
    return _guard(() => host, () async {
      final tenant = await _client.get(Uri.https(site, '/_edge/tenant_info'));
      final cloudId =
          tenant.statusCode == 200 ? _json(tenant)['cloudId'] : null;
      // cloudId comes from the site and goes into the path of a request
      // carrying the Jira credentials, so only an id shape is accepted.
      if (cloudId is! String || !_cloudId.hasMatch(cloudId)) return notFound;

      host = 'api.atlassian.com';
      final response = await _client.get(
        Uri(scheme: 'https', host: host, pathSegments: [
          'ex',
          'jira',
          cloudId,
          'rest',
          'api',
          '3',
          'project',
          a.jiraProjectKey,
        ]),
        headers: {
          'Authorization': basicAuth(a.jiraEmail, a.jiraApiToken),
          'Accept': 'application/json',
        },
      );
      switch (response.statusCode) {
        case 200:
          final types = _json(response)['issueTypes'];
          final has = types is List &&
              types.any((t) => t is Map && t['name'] == a.jiraIssueType);
          return has
              ? CheckResult.ok(
                  'Project ${a.jiraProjectKey} found, ${a.jiraIssueType} '
                  'issue type available.',
                  {'cloudId': cloudId})
              : CheckResult.fail(
                  'Project ${a.jiraProjectKey} has no "${a.jiraIssueType}" '
                  'issue type.');
        case 401:
          return const CheckResult.fail('Jira email or API token rejected.');
        case 404:
          return CheckResult.fail('Project ${a.jiraProjectKey} not found, '
              'or this account cannot see it.');
        default:
          return CheckResult.fail('Jira returned HTTP ${response.statusCode}.');
      }
    });
  }

  Future<CheckResult> slack(SetupAnswers a) =>
      _guard(() => 'slack.com', () async {
        final headers = {'Authorization': 'Bearer ${a.slackBotToken}'};
        final auth = _json(await _client
            .post(Uri.https('slack.com', '/api/auth.test'), headers: headers));
        if (auth['ok'] != true) {
          final error = auth['error'];
          return error == 'invalid_auth' || error == 'not_authed'
              ? const CheckResult.fail('Slack bot token rejected.')
              : CheckResult.fail(
                  'Slack auth.test failed: ${error ?? 'no error code'}.');
        }
        final info = _json(await _client.get(
            Uri.https('slack.com', '/api/conversations.info',
                {'channel': a.slackChannelId}),
            headers: headers));
        if (info['ok'] == true) {
          final channel = info['channel'];
          return channel is Map && channel['is_member'] == true
              ? const CheckResult.ok('Bot is in the channel.')
              : CheckResult.fail(
                  'Invite the bot to the channel: /invite @${auth['user']}');
        }
        return switch (info['error']) {
          'channel_not_found' =>
            CheckResult.fail('Channel ${a.slackChannelId} not found.'),
          'missing_scope' => const CheckResult.ok(
              'Token works. Add the channels:read scope to let setup confirm '
              'the bot is in the channel.'),
          final error =>
            CheckResult.fail('Slack conversations.info failed: $error.'),
        };
      });

  static final _cloudId = RegExp(r'^[0-9a-fA-F-]{8,64}$');

  /// A body that is not a JSON object throws [FormatException], which
  /// [_guard] reports as an unreadable answer.
  Map<String, Object?> _json(http.Response r) {
    final body = jsonDecode(r.body);
    if (body is! Map) throw const FormatException('not a JSON object');
    return body.cast<String, Object?>();
  }

  /// Runs [run], turning every error into a [CheckResult.fail] that names
  /// the host, so a check never crashes the wizard or the GUI.
  Future<CheckResult> _guard(
      String Function() host, Future<CheckResult> Function() run) async {
    try {
      return await run().timeout(_timeout);
    } on FormatException {
      return CheckResult.fail('${host()} sent an answer setup could not read.');
    } catch (e) {
      // IOException covers TLS failures (HandshakeException) as well as
      // SocketException.
      return CheckResult.fail(
          e is IOException || e is TimeoutException || e is http.ClientException
              ? 'Cannot reach ${host()}.'
              : 'Check failed for ${host()}: $e.');
    }
  }
}
