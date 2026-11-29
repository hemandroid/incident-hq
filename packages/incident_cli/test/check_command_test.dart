import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:incident_cli/src/checks.dart';
import 'package:incident_cli/src/commands/check_command.dart';
import 'package:incident_cli/src/templates.dart' as t;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('check_cmd_');
    final a = fakeAnswers();
    File(p.join(dir.path, 'config.yaml'))
        .writeAsStringSync(t.configYaml(a.configValues()));
    File(p.join(dir.path, '.env'))
        .writeAsStringSync(t.dotenv(a.secretValues('fake-app-token')));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<(int?, String, FakeChecks)> run(CheckResult slack,
      [String? useDir]) async {
    final out = StringBuffer();
    final checks = FakeChecks(slackResult: slack);
    final runner = CommandRunner<int>('incident', 'test')
      ..addCommand(CheckCommand(() => checks, out: out));
    final code = await runner.run(['check', '--dir', useDir ?? dir.path]);
    return (code, out.toString(), checks);
  }

  test('all ok exits 0 with three check marks, reading the dir settings',
      () async {
    final (code, out, checks) =
        await run(const CheckResult.ok('Bot is in the channel.'));
    expect(code, 0);
    expect(RegExp(r'^\[ok\] ', multiLine: true).allMatches(out), hasLength(3));
    expect(checks.jiraSeen.single.jiraProjectKey, 'ACME');
    expect(checks.jiraSeen.single.aiApiKey, 'fake-ai-key');
  });

  test('a failing check exits 1 and prints its message', () async {
    final (code, out, _) =
        await run(const CheckResult.fail('Slack bot token rejected.'));
    expect(code, 1);
    expect(out, contains('[!!] Slack: Slack bot token rejected.'));
    expect(RegExp(r'^\[ok\] ', multiLine: true).allMatches(out), hasLength(2));
    expect(out,
        contains('[  ] app - [  ] server - [ok] AI - [ok] Jira - [!!] Slack'));
  });

  test('a folder without settings exits 1 naming the missing keys', () async {
    final empty = Directory.systemTemp.createTempSync('check_cmd_empty_');
    addTearDown(() => empty.deleteSync(recursive: true));
    final (code, out, checks) =
        await run(const CheckResult.ok('unused'), empty.path);
    expect(code, 1);
    expect(out, contains('Missing'));
    expect(checks.jiraSeen, isEmpty);
  });
}
