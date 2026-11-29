/// Process configuration, read once at startup. A missing secret must never
/// silently become an empty string — [Config.fromMap] collects every missing
/// required variable and throws once, naming all of them.
library;

import 'dart:convert';
import 'dart:io';

/// Slack's public API origin; `SLACK_API_BASE` overrides it.
const defaultSlackApiBase = 'https://slack.com';

/// A complete HTTP Basic `Authorization` value. Includes the `Basic` scheme
/// on purpose: bare base64 makes Jira treat the call as anonymous and answer
/// `400 The target project doesn't exist`, which points at the project rather
/// than the header.
String basicAuth(String user, String token) =>
    'Basic ${base64Encode(utf8.encode('$user:$token'))}';

/// Chat-completions endpoints for the known providers. `custom` and `none`
/// have no endpoint of their own: one comes from `AI_ENDPOINT`, the other
/// turns the model off.
const Map<String, String?> aiPresetEndpoints = {
  'openai': 'https://api.openai.com/v1/chat/completions',
  'groq': 'https://api.groq.com/openai/v1/chat/completions',
  'anthropic': 'https://api.anthropic.com/v1/chat/completions',
  'github': 'https://models.github.ai/inference/chat/completions',
  'ollama': 'http://localhost:11434/v1/chat/completions',
  'custom': null,
  'none': null,
};

/// `crash/` and `/crash` both become `/crash`; `/` and empty become `''`.
/// Public so the setup CLI accepts exactly the paths the server does.
String normalisePath(String raw) {
  final stripped = raw.replaceAll(RegExp(r'^/+|/+$'), '');
  return stripped.isEmpty ? '' : '/$stripped';
}

/// Only a Jira-shaped key is accepted.
final jiraProjectKeyPattern = RegExp(r'^[A-Z][A-Z0-9_]+$');

/// `PORT` as the server reads it; the setup CLI validates answers with it too.
int parsePort(String? raw) {
  final port = raw == null ? 8787 : int.tryParse(raw);
  if (port == null || port < 1 || port > 65535) {
    throw StateError('PORT must be an integer in 1..65535, got "$raw"');
  }
  return port;
}

class Config {
  const Config._({
    required this.ingestAppToken,
    required this.jiraApiBase,
    required this.jiraCloudId,
    required this.jiraEmail,
    required this.jiraApiToken,
    required this.jiraProjectKey,
    required this.jiraBaseUrl,
    required this.slackBotToken,
    required this.slackChannelId,
    required this.slackDmUserId,
    required this.slackApiBase,
    required this.aiEndpoint,
    required this.aiApiKey,
    required this.aiModel,
    required this.aiAuthHeader,
    required this.aiApiVersion,
    required this.jiraIssueType,
    required this.port,
    required this.symbolsDir,
    required this.sourceDir,
    required this.jiraAssigneeAccountId,
    required this.jiraAutoAssign,
    required this.jiraTeamLeadAccountId,
    required this.jiraOwnerMap,
    required this.jiraTeamFieldId,
    required this.jiraTeamId,
    required this.aiPreset,
    required this.basePath,
    required this.ingestPath,
    required this.releasesDir,
    required this.dedupeMode,
    required this.dedupePath,
    required this.regressionDetection,
    required this.jiraRegressionLinkType,
    required this.rateLimitPerMinute,
    required this.minidumpDir,
    required this.minidumpStackwalk,
    required this.warnings,
  });

  /// Kept separate from [Config.fromMap] so tests never mutate global
  /// process state to exercise this class.
  factory Config.fromEnvironment() => Config.fromMap(Platform.environment);

  factory Config.fromMap(Map<String, String> env) {
    // Trim and treat "set but empty" as unset: a trailing space on a `.env`
    // line reaches Jira as a wrong project key, reported as "project doesn't
    // exist" — an error that points nowhere near the cause.
    final trimmed = <String, String>{
      for (final entry in env.entries)
        if (entry.value.trim().isNotEmpty) entry.key: entry.value.trim(),
    };
    String? present(String key) => trimmed[key];

    final preset = present('AI_PRESET') ?? 'custom';
    if (!aiPresetEndpoints.containsKey(preset)) {
      throw StateError(
        'AI_PRESET must be one of ${aiPresetEndpoints.keys.join(', ')}, '
        'got "$preset"',
      );
    }
    final aiEnabled = preset != 'none';
    final aiEndpoint =
        aiEnabled ? present('AI_ENDPOINT') ?? aiPresetEndpoints[preset] : null;

    final requiredKeys = [
      'INGEST_APP_TOKEN',
      'JIRA_CLOUD_ID',
      'JIRA_EMAIL',
      'JIRA_API_TOKEN',
      'JIRA_PROJECT_KEY',
      'JIRA_BASE_URL',
      'SLACK_BOT_TOKEN',
      'SLACK_CHANNEL_ID',
      if (aiEnabled && aiEndpoint == null) 'AI_ENDPOINT',
      if (aiEnabled && preset != 'ollama') 'AI_API_KEY',
      if (aiEnabled) 'AI_MODEL',
    ];

    final missing = [
      for (final key in requiredKeys)
        if (present(key) == null) key,
    ];
    if (missing.isNotEmpty) {
      throw StateError(
        'Missing required environment variable(s): ${missing.join(', ')}',
      );
    }

    final projectKey = present('JIRA_PROJECT_KEY')!;
    if (!jiraProjectKeyPattern.hasMatch(projectKey)) {
      throw StateError(
        'JIRA_PROJECT_KEY must match ^[A-Z][A-Z0-9_]+\$, got "$projectKey"',
      );
    }

    final releasesDir = present('RELEASES_DIR');
    if (releasesDir != null &&
        (present('SYMBOLS_DIR') != null || present('SOURCE_DIR') != null)) {
      throw StateError(
        'RELEASES_DIR replaces SYMBOLS_DIR and SOURCE_DIR; set one or the other',
      );
    }

    final ingestPath = normalisePath(present('INGEST_PATH') ?? '/ingest');
    if (ingestPath.isEmpty) {
      throw StateError('INGEST_PATH must not be empty');
    }

    final basePath = normalisePath(present('BASE_PATH') ?? '');
    // minidumpRoute swaps the ingest route's last segment for `minidump`, so
    // the two collide exactly when INGEST_PATH already ends in that segment.
    if (ingestPath.endsWith('/minidump')) {
      throw StateError('INGEST_PATH must not resolve to the minidump route');
    }

    final dedupeMode = present('DEDUPE') ?? 'jira';
    if (dedupeMode != 'jira' && dedupeMode != 'file') {
      throw StateError('DEDUPE must be jira or file, got "$dedupeMode"');
    }

    final regression = present('REGRESSION_DETECTION') ?? 'off';
    if (regression != 'on' && regression != 'off') {
      throw StateError(
        'REGRESSION_DETECTION must be on or off, got "$regression"',
      );
    }

    final rawRate = present('INGEST_RATE_LIMIT_PER_MINUTE');
    final rate = rawRate == null ? 60 : int.tryParse(rawRate);
    if (rate == null || rate < 1) {
      throw StateError(
        'INGEST_RATE_LIMIT_PER_MINUTE must be an integer >= 1, '
        'got "$rawRate"',
      );
    }

    final port = parsePort(present('PORT'));

    final authHeader = present('AI_AUTH_HEADER') ?? 'Authorization';

    // One without the other would silently set nothing, so refuse to start.
    final teamFieldId = present('JIRA_TEAM_FIELD_ID');
    final teamId = present('JIRA_TEAM_ID');
    if ((teamFieldId == null) != (teamId == null)) {
      throw StateError(
        'JIRA_TEAM_FIELD_ID and JIRA_TEAM_ID must be set together',
      );
    }

    final rawAutoAssign = present('JIRA_AUTO_ASSIGN') ?? 'false';
    if (rawAutoAssign != 'true' && rawAutoAssign != 'false') {
      throw StateError(
        'JIRA_AUTO_ASSIGN must be true or false, got "$rawAutoAssign"',
      );
    }
    final warnings = <String>[];
    var ownerMap = const <String, String>{};
    try {
      ownerMap = _ownerMap(present('JIRA_OWNER_MAP'));
    } on StateError catch (e) {
      // Only fatal when the map is in use; otherwise a stale value must not
      // take the server down.
      if (rawAutoAssign == 'true') rethrow;
      warnings.add('${e.message}; ignored while JIRA_AUTO_ASSIGN is off');
    }

    final slackApiBase = present('SLACK_API_BASE') ?? defaultSlackApiBase;
    final slackUri = Uri.tryParse(slackApiBase);
    // The bot token rides on every call, so plain http is only allowed to a
    // local fake.
    final localHttp = slackUri != null &&
        slackUri.scheme == 'http' &&
        (slackUri.host == '127.0.0.1' || slackUri.host == 'localhost');
    if (slackUri == null ||
        slackUri.host.isEmpty ||
        // `/api/chat.postMessage` is appended, so a path (even a trailing
        // `/`), query or fragment would corrupt the endpoint.
        slackUri.path.isNotEmpty ||
        slackUri.hasQuery ||
        slackUri.hasFragment ||
        !(slackUri.scheme == 'https' || localHttp)) {
      throw StateError(
        'SLACK_API_BASE must be an https origin with no path (http only for '
        '127.0.0.1 or localhost), got "$slackApiBase"',
      );
    }

    return Config._(
      ingestAppToken: present('INGEST_APP_TOKEN')!,
      jiraApiBase:
          present('JIRA_API_BASE') ?? 'https://api.atlassian.com/ex/jira',
      jiraCloudId: present('JIRA_CLOUD_ID')!,
      jiraEmail: present('JIRA_EMAIL')!,
      jiraApiToken: present('JIRA_API_TOKEN')!,
      jiraProjectKey: projectKey,
      jiraBaseUrl: present('JIRA_BASE_URL')!,
      slackBotToken: present('SLACK_BOT_TOKEN')!,
      slackChannelId: present('SLACK_CHANNEL_ID')!,
      slackDmUserId: present('SLACK_DM_USER_ID'),
      slackApiBase: slackApiBase,
      aiEndpoint: aiEndpoint,
      aiApiKey: aiEnabled ? present('AI_API_KEY') : null,
      aiModel: aiEnabled ? present('AI_MODEL') : null,
      aiAuthHeader: authHeader,
      aiApiVersion: present('AI_API_VERSION') ?? '',
      jiraIssueType: present('JIRA_ISSUE_TYPE') ?? 'Bug',
      port: port,
      symbolsDir: releasesDir ?? present('SYMBOLS_DIR') ?? 'build/symbols',
      sourceDir: present('SOURCE_DIR'),
      jiraAssigneeAccountId: present('JIRA_ASSIGNEE_ACCOUNT_ID'),
      jiraAutoAssign: rawAutoAssign == 'true',
      jiraTeamLeadAccountId: present('JIRA_TEAM_LEAD_ACCOUNT_ID'),
      jiraOwnerMap: ownerMap,
      jiraTeamFieldId: teamFieldId,
      jiraTeamId: teamId,
      aiPreset: preset,
      basePath: basePath,
      ingestPath: ingestPath,
      releasesDir: releasesDir,
      dedupeMode: dedupeMode,
      dedupePath: present('DEDUPE_PATH') ?? '.incident-dedupe.json',
      regressionDetection: regression == 'on',
      jiraRegressionLinkType: present('JIRA_REGRESSION_LINK_TYPE') ?? 'Relates',
      rateLimitPerMinute: rate,
      minidumpDir: present('MINIDUMP_DIR') ?? 'minidumps',
      minidumpStackwalk: present('MINIDUMP_STACKWALK') ?? 'minidump_stackwalk',
      warnings: warnings,
    );
  }

  final String ingestAppToken;
  final String jiraApiBase;
  final String jiraCloudId;
  final String jiraEmail;
  final String jiraApiToken;
  final String jiraProjectKey;

  /// The site URL (e.g. `https://your-team.atlassian.net`). Only for
  /// human-clickable links — API calls go through [jiraApiRoot] instead.
  final String jiraBaseUrl;

  final String slackBotToken;
  final String slackChannelId;

  /// Optional: unset skips the direct message, the channel post still goes.
  final String? slackDmUserId;

  /// Where `chat.postMessage` is sent; tests and self-hosted proxies repoint it.
  final String slackApiBase;

  /// One of [aiPresetEndpoints]'s keys. `none` turns the model off: tickets
  /// are still filed, just without an analysis.
  final String aiPreset;

  /// Endpoint and model are null only when [aiEnabled] is false.
  final String? aiEndpoint;
  final String? aiApiKey;
  final String? aiModel;

  bool get aiEnabled => aiPreset != 'none';

  /// Routes are `basePath + path`, so one server can sit behind a reverse
  /// proxy prefix.
  final String basePath;
  final String ingestPath;
  String get ingestRoute => basePath + ingestPath;
  String get healthRoute => '$basePath/health';

  /// Sibling of the ingest route, so a client derives it from the endpoint it
  /// already has.
  String get minidumpRoute =>
      '${ingestRoute.substring(0, ingestRoute.lastIndexOf('/'))}/minidump';

  /// Folder holding per-release symbols and source, when the release layout
  /// is used. Then [symbolsDir] points at it too.
  final String? releasesDir;

  /// `jira` keeps repeat-crash state in Jira; `file` keeps it in a local JSON
  /// file at [dedupePath].
  final String dedupeMode;
  final String dedupePath;

  /// `on` files a crash that returns after its ticket was resolved as a new,
  /// linked ticket. Off by default.
  final bool regressionDetection;

  /// The Jira issue link type between a regression and its original ticket.
  final String jiraRegressionLinkType;
  final int rateLimitPerMinute;

  /// Where uploaded minidumps wait for decoding, and the `minidump_stackwalk`
  /// binary that decodes them.
  final String minidumpDir;
  final String minidumpStackwalk;

  /// `Authorization` for Groq/OpenAI-compatible APIs, `api-key` for Azure AI
  /// Foundry. See [aiAuthHeaderEntry] for the matching value format.
  final String aiAuthHeader;

  /// Appended as an `api-version` query parameter when non-empty; Azure
  /// requires it, Groq ignores it.
  final String aiApiVersion;

  final String jiraIssueType;
  final int port;
  final String symbolsDir;

  /// A checkout of the code the crashing build came from. Optional: lets
  /// tickets show code-level fixes.
  final String? sourceDir;

  /// Jira account id new tickets are assigned to. Optional: unset leaves them
  /// unassigned, and it is an id, not a secret.
  final String? jiraAssigneeAccountId;

  /// Assign new tickets to the author of the crashing line, then the code
  /// owner, the team lead and [jiraAssigneeAccountId]. Off by default.
  final bool jiraAutoAssign;

  /// Jira account id for tickets with no author or code owner match.
  final String? jiraTeamLeadAccountId;

  /// CODEOWNERS owner or git email, lowercased, to Jira account id. Never
  /// printed: keys can be emails.
  final Map<String, String> jiraOwnerMap;

  /// Problems that did not stop startup. The server prints each one.
  final List<String> warnings;

  /// The site's Team custom field id and the team to set on new tickets.
  /// Optional, but only as a pair.
  final String? jiraTeamFieldId;
  final String? jiraTeamId;

  String get jiraApiRoot => '$jiraApiBase/$jiraCloudId/rest/api/3';

  String get jiraBasicAuth => basicAuth(jiraEmail, jiraApiToken);

  /// When the header is `Authorization` the value must be `Bearer <key>`;
  /// Azure's `api-key` wants the bare key. Makes swapping Groq for Azure a
  /// config change, not a code change. Null when there is no key (local
  /// Ollama), so no empty credential is ever sent.
  MapEntry<String, String>? get aiAuthHeaderEntry {
    final key = aiApiKey;
    if (key == null) return null;
    return MapEntry(
      aiAuthHeader,
      aiAuthHeader == 'Authorization' ? 'Bearer $key' : key,
    );
  }

  /// Omits every secret field, so a stray `print(config)` can't leak one.
  @override
  String toString() => 'Config('
      'jiraApiRoot: $jiraApiRoot, '
      'jiraBaseUrl: $jiraBaseUrl, '
      'jiraProjectKey: $jiraProjectKey, '
      'jiraIssueType: $jiraIssueType, '
      'aiPreset: $aiPreset, '
      'aiEndpoint: $aiEndpoint, '
      'aiModel: $aiModel, '
      'aiAuthHeader: $aiAuthHeader, '
      'basePath: $basePath, '
      'ingestPath: $ingestPath, '
      'releasesDir: ${releasesDir ?? 'unset'}, '
      'dedupeMode: $dedupeMode, '
      'regressionDetection: $regressionDetection, '
      'jiraRegressionLinkType: $jiraRegressionLinkType, '
      'minidumpDir: $minidumpDir, '
      'minidumpStackwalk: $minidumpStackwalk, '
      'port: $port, '
      'symbolsDir: $symbolsDir, '
      'sourceDir: ${sourceDir ?? 'unset'}, '
      'jiraAutoAssign: $jiraAutoAssign, '
      'jiraAssigneeAccountId: ${jiraAssigneeAccountId ?? 'unset'}, '
      'jiraTeamId: ${jiraTeamId ?? 'unset'})';
}

/// `@org/team=accountId,dev@acme.com=accountId`. Keys are matched without
/// case, because CODEOWNERS and git emails differ in case from Jira's.
Map<String, String> _ownerMap(String? raw) {
  if (raw == null) return const {};
  final out = <String, String>{};
  for (final entry in raw.split(',')) {
    final eq = entry.indexOf('=');
    final key = eq < 0 ? '' : entry.substring(0, eq).trim().toLowerCase();
    final value = eq < 0 ? '' : entry.substring(eq + 1).trim();
    if (key.isEmpty || value.isEmpty || value.contains(RegExp(r'\s'))) {
      // Does not echo the entry: it can hold an email.
      throw StateError(
        'JIRA_OWNER_MAP entries must look like owner=accountId, '
        'separated by commas',
      );
    }
    out[key] = value;
  }
  return out;
}
