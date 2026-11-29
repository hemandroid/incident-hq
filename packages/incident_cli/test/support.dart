import 'dart:io';

import 'package:incident_cli/src/checks.dart';
import 'package:incident_cli/src/setup_answers.dart';
import 'package:path/path.dart' as p;

/// Compiles test/support/fake_engine.dart into [dir] and returns the
/// binary's path. Run from packages/incident_cli, as `dart test` does.
Future<String> compileFakeEngine(Directory dir) async {
  final out = p.join(dir.path, 'fake_engine');
  final r = await Process.run(
      'dart', ['compile', 'exe', 'test/support/fake_engine.dart', '-o', out]);
  if (r.exitCode != 0) throw StateError('${r.stdout}${r.stderr}');
  return out;
}

SetupAnswers fakeAnswers({
  DeployTarget deployTarget = DeployTarget.docker,
  String? jiraCloudId = 'fake-cloud-id',
  String? aiModel = 'fake-model',
  String? aiApiKey = 'fake-ai-key',
  String? aiEndpoint,
  String? assignee,
  String basePath = '',
  String ingestPath = '/ingest',
}) =>
    SetupAnswers(
      projectName: 'acme_server',
      basePath: basePath,
      ingestPath: ingestPath,
      aiPreset: 'openai',
      aiModel: aiModel,
      aiApiKey: aiApiKey,
      aiEndpoint: aiEndpoint,
      jiraSite: 'example.atlassian.net',
      jiraEmail: 'dev@example.com',
      jiraApiToken: 'fake-token',
      jiraProjectKey: 'ACME',
      jiraAssigneeAccountId: assignee,
      jiraCloudId: jiraCloudId,
      slackBotToken: 'fake-slack-token',
      slackChannelId: 'C0FAKE',
      deployTarget: deployTarget,
    );

/// Scripted [ConnectionChecks] that records the answers each Jira check saw.
/// [jiraResults] answer successive Jira checks; once used up, Jira passes.
class FakeChecks implements ConnectionChecks {
  FakeChecks({
    this.jiraResults = const [],
    this.slackResult = const CheckResult.ok('slack ok'),
  });

  final List<CheckResult> jiraResults;
  final CheckResult slackResult;
  final jiraSeen = <SetupAnswers>[];

  @override
  Future<CheckResult> ai(SetupAnswers a) async => const CheckResult.ok('ai ok');

  @override
  Future<CheckResult> jira(SetupAnswers a) async {
    jiraSeen.add(a);
    return jiraSeen.length <= jiraResults.length
        ? jiraResults[jiraSeen.length - 1]
        : const CheckResult.ok('jira ok', {'cloudId': 'fake-cloud-id'});
  }

  @override
  Future<CheckResult> slack(SetupAnswers a) async => slackResult;
}
