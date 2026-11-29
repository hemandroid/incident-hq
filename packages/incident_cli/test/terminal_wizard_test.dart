import 'package:incident_cli/src/checks.dart';
import 'package:incident_cli/src/prompter.dart';
import 'package:incident_cli/src/setup_answers.dart';
import 'package:incident_cli/src/terminal_wizard.dart';
import 'package:incident_cli/src/ui.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Answers questions from a queue keyed by question text; an unscripted
/// question takes its default, as pressing Enter would.
class FakePrompter implements Prompter {
  FakePrompter(Map<String, List<Object>> script)
      : _script = {
          for (final e in script.entries) e.key: [...e.value]
        };

  final Map<String, List<Object>> _script;
  final asked = <String>[];
  final defaults = <String, String?>{};
  final errors = <String>[];

  /// Everything printed, in order.
  final out = <String>[];

  Object? _next(String q) {
    asked.add(q);
    final queue = _script[q];
    return queue == null || queue.isEmpty ? null : queue.removeAt(0);
  }

  @override
  String ask(String question, {String? defaultValue, bool secret = false}) {
    defaults[question] = defaultValue;
    return (_next(question) as String?) ?? defaultValue ?? '';
  }

  @override
  T choose<T>(String question, List<T> options,
          {T? defaultValue, String Function(T)? display}) =>
      (_next(question) as T?) ?? defaultValue ?? options.first;

  @override
  bool confirm(String question, {bool defaultValue = true}) =>
      (_next(question) as bool?) ?? defaultValue;

  @override
  void info(String m) => out.add(m);
  @override
  void success(String m) => out.add(m);
  @override
  void error(String m) {
    errors.add(m);
    out.add(m);
  }
}

const _happy = <String, List<Object>>{
  'AI provider': ['openai'],
  'Model (e.g. llama-3.3-70b)': ['fake-model'],
  'API key': ['fake-ai-key'],
  'Jira site (e.g. acme.atlassian.net)': ['example.atlassian.net'],
  'Jira account email': ['dev@example.com'],
  'Jira API token': ['fake-token'],
  'Jira project key': ['ACME'],
  'Slack bot token': ['fake-slack-token'],
  'Slack channel ID': ['C0FAKE'],
};

Future<SetupAnswers?> run(FakePrompter p, [FakeChecks? checks]) =>
    runTerminalWizard(
      ui: Ui(plain: true, emit: p.info),
      prompter: p,
      checks: checks ?? FakeChecks(),
      projectName: 'acme_server',
    );

void main() {
  test('happy path returns the answers, with the cloud id from the check',
      () async {
    final a = (await run(FakePrompter(_happy)))!;
    expect(a.projectName, 'acme_server');
    expect(a.ingestPath, '/ingest');
    expect(a.port, 8787);
    expect(a.aiPreset, 'openai');
    expect(a.aiModel, 'fake-model');
    expect(a.aiApiKey, 'fake-ai-key');
    expect(a.jiraSite, 'example.atlassian.net');
    expect(a.jiraProjectKey, 'ACME');
    expect(a.jiraIssueType, 'Bug');
    expect(a.jiraCloudId, 'fake-cloud-id');
    expect(a.slackChannelId, 'C0FAKE');
    expect(a.deployTarget, DeployTarget.docker);
  });

  test('ollama never asks for a key', () async {
    final p = FakePrompter({
      ..._happy,
      'AI provider': ['ollama']
    });
    final a = (await run(p))!;
    expect(p.asked, isNot(contains('API key')));
    expect(a.aiApiKey, isNull);
  });

  test('none asks no AI questions', () async {
    final p = FakePrompter({
      ..._happy,
      'AI provider': ['none']
    });
    final a = (await run(p))!;
    expect(
        p.asked,
        isNot(anyOf(contains('API key'), contains('Model (e.g. llama-3.3-70b)'),
            contains('Chat-completions endpoint URL'))));
    expect(a.aiPreset, 'none');
    expect(a.aiModel, isNull);
  });

  test('custom asks for the endpoint', () async {
    final p = FakePrompter({
      ..._happy,
      'AI provider': ['custom'],
      'Chat-completions endpoint URL': ['https://llm.example.com/v1/chat'],
    });
    expect((await run(p))!.aiEndpoint, 'https://llm.example.com/v1/chat');
  });

  test('a failed Jira check retried keeps the second token', () async {
    final p = FakePrompter({
      ..._happy,
      'Jira API token': ['bad-token', 'good-token'],
      'Try again?': [true],
    });
    final checks = FakeChecks(jiraResults: [
      const CheckResult.fail('Jira email or API token rejected.')
    ]);
    final a = (await run(p, checks))!;
    expect(checks.jiraSeen.map((a) => a.jiraApiToken),
        ['bad-token', 'good-token']);
    expect(a.jiraApiToken, 'good-token');
    expect(p.errors.single, contains('Jira email or API token rejected.'));
    // Retry offers the previous plain answers, never the secret.
    expect(p.defaults['Jira account email'], 'dev@example.com');
    expect(p.defaults['Jira API token'], isNull);
  });

  test('declining the retry returns null', () async {
    final p = FakePrompter({
      ..._happy,
      'Try again?': [false]
    });
    final checks = FakeChecks(jiraResults: [const CheckResult.fail('nope')]);
    expect(await run(p, checks), isNull);
    expect(p.asked, isNot(contains('Slack bot token')));
  });

  test('a malformed answer is rejected without echoing it, then retried',
      () async {
    final p = FakePrompter({
      ..._happy,
      'Port': ['not-a-port', '9000'],
    });
    final a = (await run(p))!;
    expect(a.port, 9000);
    expect(p.errors.single, contains('port'));
    expect(p.errors.single, isNot(contains('not-a-port')));
  });

  test('a full run prints headers, the strip filling, and no secret', () async {
    final p = FakePrompter(_happy);
    await run(p);
    final text = p.out.join('\n');
    expect(text, contains('Step 1 of 6 - Server'));
    expect(text, contains('Step 3 of 6 - Jira'));
    expect(text, contains('Where each crash becomes a ticket.'));
    expect(text, contains('[ok] ai ok'));
    // The strip prints at the start and the end only.
    expect(text,
        contains('[  ] app - [  ] server - [  ] AI - [  ] Jira - [  ] Slack'));
    expect(text,
        contains('[  ] app - [ok] server - [ok] AI - [ok] Jira - [ok] Slack'));
    expect(RegExp(r'\] app - ').allMatches(text), hasLength(2));
    expect(text, contains('\n\nStep 3 of 6 - Jira'));
    for (final secret in ['fake-ai-key', 'fake-token', 'fake-slack-token']) {
      expect(text, isNot(contains(secret)));
    }
  });

  test('a failure shows the problem with a fix, then still failing', () async {
    final p = FakePrompter({
      ..._happy,
      'Jira API token': ['t1', 't2', 't3'],
      'Try again?': [true, true],
    });
    final checks = FakeChecks(jiraResults: [
      const CheckResult.fail('Jira rejected.'),
      const CheckResult.fail('Jira rejected.'),
    ]);
    await run(p, checks);
    expect(p.errors[0], startsWith('[!!] Jira rejected. Check the site'));
    expect(p.errors[1], '[!!] Still failing: Jira rejected.');
  });

  test('a bad port is re-asked alone, inline', () async {
    final p = FakePrompter({
      ..._happy,
      'Port': ['99999', '9000'],
    });
    final a = (await run(p))!;
    expect(a.port, 9000);
    expect(p.asked.where((q) => q == 'Port'), hasLength(2));
    expect(p.asked.where((q) => q == 'Ingest path'), hasLength(1));
    expect(p.errors.single, contains('port'));
  });
}
