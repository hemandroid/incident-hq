/// What the wizard collects, and its two on-disk shapes: non-secret settings
/// for `config.yaml`, secrets for `.env`. Secrets never appear in the first.
library;

import 'package:incident_config/incident_config.dart'
    show jiraProjectKeyPattern, normalisePath, parsePort;

enum DeployTarget { docker, render }

class SetupAnswers {
  /// One source for the defaults the terminal wizard and the setup page offer.
  static const defaultIngestPath = '/ingest';
  static const defaultPort = 8787;
  static const defaultJiraIssueType = 'Bug';

  SetupAnswers({
    required this.projectName,
    this.basePath = '',
    this.ingestPath = defaultIngestPath,
    this.port = defaultPort,
    required this.aiPreset,
    this.aiModel,
    this.aiApiKey,
    this.aiEndpoint,
    required this.jiraSite,
    required this.jiraEmail,
    required this.jiraApiToken,
    required this.jiraProjectKey,
    this.jiraIssueType = defaultJiraIssueType,
    this.jiraAssigneeAccountId,
    this.jiraCloudId,
    required this.slackBotToken,
    required this.slackChannelId,
    this.deployTarget = DeployTarget.docker,
  });

  factory SetupAnswers.fromJson(Map<String, Object?> json) =>
      SetupAnswers._read(_Fields((key) => json[key], 'setup answer(s)'));

  /// Inverse of [configValues] plus [secretValues]. `projectName` is not in
  /// either file, so it becomes `server`.
  factory SetupAnswers.fromEnvironment(Map<String, String> env) {
    final baseUrl = env['JIRA_BASE_URL'] ?? '';
    final Uri? jiraUrl;
    try {
      jiraUrl = baseUrl.isEmpty ? null : Uri.parse(baseUrl);
    } on FormatException {
      throw StateError('JIRA_BASE_URL is not a valid URL');
    }
    // configValues() always writes https, so any other scheme would be
    // silently rewritten on the next save.
    if (jiraUrl != null && jiraUrl.scheme != 'https') {
      throw StateError('JIRA_BASE_URL must start with https://');
    }
    return SetupAnswers._read(_Fields(
      (key) => switch (key) {
        'projectName' => 'server',
        // Authority, not host: user info or a path must fail validation
        // rather than be silently dropped.
        'jiraSite' => jiraUrl == null
            ? null
            : jiraUrl.authority + (jiraUrl.path == '/' ? '' : jiraUrl.path),
        _ => env[_envKeys[key]],
      },
      'setting(s)',
      // A developer fixes their .env by its key names, not ours.
      name: (key) => key == 'jiraSite' ? 'JIRA_BASE_URL' : _envKeys[key]!,
    ));
  }

  /// Every value lands in `.env`, `config.yaml`, `render.yaml` or a URL, so
  /// shapes are checked here, where both sources meet.
  factory SetupAnswers._read(_Fields r) {
    final opt = r.opt, req = r.req;
    r
      ..check('jiraSite', _host)
      ..check('jiraProjectKey', jiraProjectKeyPattern)
      ..check('jiraCloudId', _plainToken)
      ..check('deployTarget', _deployTarget);
    // Normalised as the server does, so any path it would serve is accepted.
    String path(String key, String fallback) {
      final p = normalisePath(opt(key) ?? fallback);
      if (!_path.hasMatch(p)) r.invalid(key);
      return p;
    }

    int port() {
      try {
        return parsePort(opt('port'));
      } on StateError {
        // Recorded, not thrown, so every other bad key is named alongside it;
        // throwIfBad() below then rejects the placeholder.
        r.invalid('port');
        return 0;
      }
    }

    final answers = SetupAnswers(
      projectName: req('projectName'),
      basePath: path('basePath', ''),
      ingestPath: path('ingestPath', defaultIngestPath),
      port: port(),
      aiPreset: req('aiPreset'),
      aiModel: opt('aiModel'),
      aiApiKey: opt('aiApiKey'),
      aiEndpoint: opt('aiEndpoint'),
      jiraSite: req('jiraSite'),
      jiraEmail: req('jiraEmail'),
      jiraApiToken: req('jiraApiToken'),
      jiraProjectKey: req('jiraProjectKey'),
      jiraIssueType: opt('jiraIssueType') ?? defaultJiraIssueType,
      jiraAssigneeAccountId: opt('jiraAssigneeAccountId'),
      jiraCloudId: opt('jiraCloudId'),
      slackBotToken: req('slackBotToken'),
      slackChannelId: req('slackChannelId'),
      deployTarget: DeployTarget.values.asNameMap()[opt('deployTarget')] ??
          DeployTarget.docker,
    );
    r.throwIfBad();
    return answers;
  }

  static final _host = RegExp(r'^[A-Za-z0-9.-]+(:\d+)?$');
  static final _path = RegExp(r'^(/[A-Za-z0-9._~-]+)*$');
  static final _plainToken = RegExp(r'^[A-Za-z0-9-]+$');
  static final _deployTarget =
      RegExp('^(${DeployTarget.values.map((t) => t.name).join('|')})\$');

  /// Answer field to its `config.yaml` / `.env` key.
  static const _envKeys = {
    'basePath': 'BASE_PATH',
    'ingestPath': 'INGEST_PATH',
    'port': 'PORT',
    'aiPreset': 'AI_PRESET',
    'aiModel': 'AI_MODEL',
    'aiApiKey': 'AI_API_KEY',
    'aiEndpoint': 'AI_ENDPOINT',
    'jiraEmail': 'JIRA_EMAIL',
    'jiraApiToken': 'JIRA_API_TOKEN',
    'jiraProjectKey': 'JIRA_PROJECT_KEY',
    'jiraIssueType': 'JIRA_ISSUE_TYPE',
    'jiraAssigneeAccountId': 'JIRA_ASSIGNEE_ACCOUNT_ID',
    'jiraCloudId': 'JIRA_CLOUD_ID',
    'slackBotToken': 'SLACK_BOT_TOKEN',
    'slackChannelId': 'SLACK_CHANNEL_ID',
  };

  final String projectName;
  final String basePath;
  final String ingestPath;
  final int port;
  final String aiPreset;
  final String? aiModel;
  final String? aiApiKey;
  final String? aiEndpoint;

  /// Host only, e.g. `acme.atlassian.net`.
  final String jiraSite;
  final String jiraEmail;
  final String jiraApiToken;
  final String jiraProjectKey;
  final String jiraIssueType;
  final String? jiraAssigneeAccountId;
  final String? jiraCloudId;
  final String slackBotToken;
  final String slackChannelId;
  final DeployTarget deployTarget;

  /// Non-secret settings, for `config.yaml`.
  Map<String, String> configValues() => {
        'BASE_PATH': basePath,
        'INGEST_PATH': ingestPath,
        'PORT': '$port',
        'AI_PRESET': aiPreset,
        if (aiModel != null) 'AI_MODEL': aiModel!,
        if (aiEndpoint != null) 'AI_ENDPOINT': aiEndpoint!,
        'JIRA_BASE_URL': 'https://$jiraSite',
        'JIRA_CLOUD_ID': jiraCloudId ?? '',
        'JIRA_PROJECT_KEY': jiraProjectKey,
        'JIRA_ISSUE_TYPE': jiraIssueType,
        if (jiraAssigneeAccountId != null)
          'JIRA_ASSIGNEE_ACCOUNT_ID': jiraAssigneeAccountId!,
        'SLACK_CHANNEL_ID': slackChannelId,
        'RELEASES_DIR': 'releases',
        'DEDUPE': 'jira',
      };

  /// Secrets, for `.env`.
  Map<String, String> secretValues(String appToken) => {
        'INGEST_APP_TOKEN': appToken,
        'JIRA_EMAIL': jiraEmail,
        'JIRA_API_TOKEN': jiraApiToken,
        'SLACK_BOT_TOKEN': slackBotToken,
        if (aiApiKey != null) 'AI_API_KEY': aiApiKey!,
      };

  Map<String, Object?> toJson() => {
        'projectName': projectName,
        'basePath': basePath,
        'ingestPath': ingestPath,
        'port': port,
        'aiPreset': aiPreset,
        'aiModel': aiModel,
        'aiApiKey': aiApiKey,
        'aiEndpoint': aiEndpoint,
        'jiraSite': jiraSite,
        'jiraEmail': jiraEmail,
        'jiraApiToken': jiraApiToken,
        'jiraProjectKey': jiraProjectKey,
        'jiraIssueType': jiraIssueType,
        'jiraAssigneeAccountId': jiraAssigneeAccountId,
        'jiraCloudId': jiraCloudId,
        'slackBotToken': slackBotToken,
        'slackChannelId': slackChannelId,
        'deployTarget': deployTarget.name,
      };
}

/// Reads optional and required values from either source, collecting every
/// missing or malformed key so one error names them all. Values are never
/// echoed: some are secrets.
class _Fields {
  _Fields(this._lookup, this._label, {String Function(String key)? name})
      : _name = name ?? ((key) => key);

  final Object? Function(String key) _lookup;
  final String _label;
  final String Function(String key) _name;
  final List<String> _missing = [];
  final Set<String> _invalid = {};

  /// A line break would split one `.env` or YAML line into several.
  static final _control = RegExp(r'[\x00-\x1f\x7f]');

  /// Empty counts as absent: a blank form field is not an answer.
  String? opt(String key) {
    final v = _lookup(key);
    if (v == null || '$v'.isEmpty) return null;
    if (_control.hasMatch('$v')) _invalid.add(_name(key));
    return '$v';
  }

  void check(String key, RegExp pattern) {
    final v = opt(key);
    if (v != null && !pattern.hasMatch(v)) invalid(key);
  }

  void invalid(String key) => _invalid.add(_name(key));

  String req(String key) {
    final v = opt(key);
    if (v == null) _missing.add(_name(key));
    return v ?? '';
  }

  void throwIfBad() {
    if (_missing.isEmpty && _invalid.isEmpty) return;
    throw StateError([
      if (_missing.isNotEmpty) 'Missing $_label: ${_missing.join(', ')}',
      if (_invalid.isNotEmpty) 'Invalid $_label: ${_invalid.join(', ')}',
    ].join('. '));
  }
}
