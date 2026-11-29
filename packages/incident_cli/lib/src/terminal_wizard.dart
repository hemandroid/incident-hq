/// The five-step terminal setup: project, AI model, Jira, Slack, deploy target.
/// Every step that talks to a service is checked live before the next one, so
/// a wrong key is fixed while the developer still has it in hand.
library;

import 'package:incident_config/incident_config.dart'
    show aiPresetEndpoints, parsePort;

import 'checks.dart';
import 'prompter.dart';
import 'setup_answers.dart';
import 'ui.dart';

/// Stand-ins for answers not given yet, so the early steps (here and in the
/// web GUI) can build a [SetupAnswers] (and reject malformed input) before the later ones are asked.
const notAskedYet = <String, Object?>{
  'jiraSite': 'not-asked-yet.invalid',
  'jiraEmail': 'not-asked-yet',
  'jiraApiToken': 'not-asked-yet',
  'jiraProjectKey': 'NOTASKED',
  'slackBotToken': 'not-asked-yet',
  'slackChannelId': 'NOTASKED',
};

/// Returns the answers, or `null` when the developer gives up after a failed
/// step. Secret answers are never offered as defaults when a step is retried.
/// [ui] is shared with the caller so the finish screen can reuse the strip.
Future<SetupAnswers?> runTerminalWizard({
  required Prompter prompter,
  required ConnectionChecks checks,
  required String projectName,
  Ui? ui,
}) async {
  ui ??= Ui.detect(prompter.info);
  final u = ui;
  final v = <String, Object?>{'projectName': projectName, 'aiPreset': 'groq'};

  String? ask(
    String key,
    String question, {
    bool secret = false,
    String? hint,
  }) {
    if (hint != null) u.hint(hint);
    final answer = prompter.ask(
      question,
      defaultValue: secret ? null : v[key] as String?,
      secret: secret,
    );
    return answer.isEmpty ? null : answer;
  }

  /// Shows the header, then asks, validates and checks until the step passes.
  /// A malformed answer surfaces as a [StateError] from [SetupAnswers], with
  /// the same retry; the retry offers the earlier plain answers as defaults,
  /// so only the bad field needs retyping. [node] is the strip node this step
  /// turns green or red; [fix] says what to look at when the check fails.
  Future<CheckResult?> step(
    int n,
    String title,
    String purpose,
    int? node,
    String fix,
    void Function() askAll,
    Future<CheckResult> Function(SetupAnswers) check,
  ) async {
    u.header(n, _steps, title, purpose);
    String? lastFailure;
    while (true) {
      askAll();
      CheckResult result;
      try {
        result = await u.spin(
          'Checking $title...',
          () => check(SetupAnswers.fromJson({...notAskedYet, ...v})),
        );
      } on StateError catch (e) {
        result = CheckResult.fail(e.message);
      }
      if (result.ok) {
        if (node != null) u.states[node] = NodeState.ok;
        prompter.success(u.ok(result.message));
        return result;
      }
      if (node != null) u.states[node] = NodeState.fail;
      // The same failure twice is one line, not another block.
      prompter.error(
        result.message == lastFailure
            ? u.bad('Still failing: ${result.message}')
            : u.bad('${result.message} $fix'),
      );
      lastFailure = result.message;
      if (!prompter.confirm('Try again?')) return null;
    }
  }

  u.strip();
  final project = await step(
    1,
    'Server',
    'Where your incident server listens for crashes.',
    1,
    'Use a port from 1 to 65535 and paths like /ingest.',
    () {
      v['basePath'] = ask(
        'basePath',
        'Base path (empty for none)',
        hint: 'Prefix in front of every route, e.g. /incidents. Optional.',
      );
      v['ingestPath'] = ask(
            'ingestPath',
            'Ingest path',
            hint: 'Where your app posts crashes.',
          ) ??
          SetupAnswers.defaultIngestPath;
      // The port is checked here so only this field is asked again.
      while (true) {
        v['port'] = ask('port', 'Port', hint: 'Local port, 1 to 65535.') ??
            '${SetupAnswers.defaultPort}';
        try {
          parsePort(v['port'] as String);
          break;
        } on StateError {
          prompter.error(u.bad('The port must be a number from 1 to 65535.'));
          v['port'] = null;
        }
      }
    },
    (_) async => const CheckResult.ok('Project settings accepted.'),
  );
  if (project == null) return null;

  final ai = await step(
    2,
    'AI model',
    'The model that writes the root cause for each crash.',
    2,
    checkFixes['ai']!,
    () {
      u.hint('Pick "none" to skip AI; Ollama needs no key.');
      final preset = prompter.choose<String>(
        'AI provider',
        aiPresetEndpoints.keys.toList(),
        defaultValue: v['aiPreset'] as String,
      );
      v['aiPreset'] = preset;
      v['aiModel'] = preset == 'none'
          ? null
          : ask(
              'aiModel',
              'Model (e.g. llama-3.3-70b)',
              hint: "The provider's model name.",
            );
      // A local Ollama needs no key.
      v['aiApiKey'] = preset == 'none' || preset == 'ollama'
          ? null
          : ask(
              'aiApiKey',
              'API key',
              secret: true,
              hint: 'Typed hidden. Stored only in .env.',
            );
      v['aiEndpoint'] = preset == 'custom'
          ? ask(
              'aiEndpoint',
              'Chat-completions endpoint URL',
              hint: 'Full https URL of the chat-completions route.',
            )
          : null;
    },
    checks.ai,
  );
  if (ai == null) return null;

  final jira = await step(
    3,
    'Jira',
    'Where each crash becomes a ticket.',
    3,
    checkFixes['jira']!,
    () {
      v['jiraSite'] = ask(
        'jiraSite',
        'Jira site (e.g. acme.atlassian.net)',
        hint: 'Your Atlassian cloud host name.',
      );
      v['jiraEmail'] = ask(
        'jiraEmail',
        'Jira account email',
        hint: 'The account that owns the API token.',
      );
      v['jiraApiToken'] = ask(
        'jiraApiToken',
        'Jira API token',
        secret: true,
        hint: 'Typed hidden. Create one in Atlassian security.',
      );
      v['jiraProjectKey'] = ask(
        'jiraProjectKey',
        'Jira project key',
        hint: 'The capital letters before ticket numbers, e.g. ACME.',
      );
      v['jiraIssueType'] =
          ask('jiraIssueType', 'Issue type', hint: 'Ticket type to create.') ??
              SetupAnswers.defaultJiraIssueType;
      v['jiraAssigneeAccountId'] = ask(
        'jiraAssigneeAccountId',
        'Assignee account ID (optional)',
        hint: 'Leave empty to keep tickets unassigned.',
      );
    },
    checks.jira,
  );
  if (jira == null) return null;
  v['jiraCloudId'] = jira.data['cloudId'];

  final slack = await step(
    4,
    'Slack',
    'Where the team hears about each new crash.',
    4,
    checkFixes['slack']!,
    () {
      v['slackBotToken'] = ask(
        'slackBotToken',
        'Slack bot token',
        secret: true,
        hint: 'Typed hidden. Starts with xoxb-.',
      );
      v['slackChannelId'] = ask(
        'slackChannelId',
        'Slack channel ID',
        hint: 'The channel ID (C...), not its name.',
      );
    },
    checks.slack,
  );
  if (slack == null) return null;
  u.strip();

  u.header(5, _steps, 'Deploy target', 'Which deploy files to generate.');
  v['deployTarget'] = prompter
      .choose<DeployTarget>(
        'Deploy target',
        DeployTarget.values,
        defaultValue: DeployTarget.docker,
        display: (t) => t.name,
      )
      .name;
  return SetupAnswers.fromJson(v);
}

/// Step 6, the test crash, runs in the create command.
const _steps = 6;
