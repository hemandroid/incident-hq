import 'dart:io';

import 'package:incident_cli/src/commands/create_command.dart';
import 'package:incident_cli/src/generator.dart';
import 'package:incident_cli/src/ui.dart';
import 'package:args/command_runner.dart';
import 'package:test/test.dart';

import 'support.dart';
import 'terminal_wizard_test.dart' show FakePrompter;

/// Runs the whole plain-mode create flow with fake keys, fake checks and the
/// fake engine. Set TRANSCRIPT_OUT to a path to save the joined output.
void main() {
  test('plain create run prints recap, files, next steps and the ticket',
      () async {
    final dir = Directory.systemTemp.createTempSync('create_transcript');
    addTearDown(() => dir.deleteSync(recursive: true));
    final target = Directory('${dir.path}/acme_server');
    final prompter = FakePrompter({
      'AI provider': ['openai'],
      'Model (e.g. llama-3.3-70b)': ['fake-model'],
      'API key': ['fake-ai-key'],
      'Jira site (e.g. acme.atlassian.net)': ['example.atlassian.net'],
      'Jira account email': ['dev@example.com'],
      'Jira API token': ['fake-token'],
      'Jira project key': ['ACME'],
      'Slack bot token': ['fake-slack-token'],
      'Slack channel ID': ['C0FAKE'],
    });
    final engine = await compileFakeEngine(dir);
    final runner = CommandRunner<int>('incident', 'test')
      ..addCommand(CreateCommand(
        () => FakeChecks(),
        () => prompter,
        ProjectGenerator.new,
        ui: Ui(plain: true, emit: prompter.info, frameDelay: Duration.zero),
        env: {'INCIDENT_ENGINE_BINARY': engine},
      ));
    final code = await runner.run(['create', target.path]);
    final text = prompter.out.join('\n');
    final save = Platform.environment['TRANSCRIPT_OUT'];
    if (save != null) File(save).writeAsStringSync('$text\n');

    expect(code, 0, reason: text);
    expect(text, contains('What you set up'));
    expect(text, matches(RegExp(r'Wrote \d+ files to ')));
    expect(text, isNot(contains('Files written')));
    expect(text, contains('.env holds your keys'));
    expect(text, contains('Next: cd'));
    expect(text, contains('incident engine fetch && incident run'));
    expect('Ticket filed: '.allMatches(text), hasLength(1));
    expect(text, contains('Slack:  channel C0FAKE'));
    for (final secret in ['fake-ai-key', 'fake-token', 'fake-slack-token']) {
      expect(text, isNot(contains(secret)));
    }
  });
}
