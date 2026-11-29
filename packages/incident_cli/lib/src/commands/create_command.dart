import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:path/path.dart' as p;

import '../checks.dart';
import '../generator.dart';
import '../gui/gui_server.dart';
import '../product.dart';
import '../prompter.dart';
import '../setup_answers.dart';
import '../terminal_wizard.dart';
import '../test_crash.dart';
import '../ui.dart';

/// Asks the questions, checks the keys live, then writes the server project.
class CreateCommand extends Command<int> {
  CreateCommand(this._checks, this._prompter, this._generator,
      {Ui? ui, Map<String, String>? env})
      : _ui = ui,
        _env = env {
    argParser.addFlag('ui',
        negatable: false,
        help: 'Answer the questions in a page on this machine (127.0.0.1).');
  }

  final ConnectionChecks Function() _checks;
  final Prompter Function() _prompter;
  final ProjectGenerator Function() _generator;
  final Ui? _ui;

  /// Where the test crash looks for INCIDENT_ENGINE_BINARY; the process
  /// environment when null.
  final Map<String, String>? _env;

  @override
  final name = 'create';
  @override
  String get description =>
      'Set up a new $productName server project in <dir>.';
  @override
  String get invocation => '${runner!.executableName} create <dir>';

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length != 1) usageException('Give the folder to create.');
    final target = Directory(rest.single);
    final prompter = _prompter();

    // Found now, not after fifteen answers and three pasted keys.
    final problem = targetProblem(target);
    if (problem != null) {
      prompter.error(problem);
      return 1;
    }
    final generator = _generator();
    if (argResults!['ui'] as bool) return _runGui(prompter, generator, target);
    final ui = _ui ?? Ui.detect(prompter.info);
    final answers = await runTerminalWizard(
      ui: ui,
      prompter: prompter,
      checks: _checks(),
      projectName: packageNameFor(p.basename(p.absolute(target.path))),
    );
    if (answers == null) {
      prompter.error('Setup stopped. Nothing was written.');
      return 1;
    }
    final GeneratedProject project;
    try {
      project = await generator.generate(answers, target);
    } on StateError catch (e) {
      prompter.error(e.message);
      return 1;
    }
    prompter
      ..success(ui.ok('Wrote ${project.files.length} files to ${target.path}.'))
      ..info('\nWhat you set up\n${ui.table(_recap(answers))}')
      ..info('.env holds your keys. It is git-ignored; keep it that way.')
      ..info('Next: cd ${target.path} && $productName engine fetch && '
          '$productName run')
      ..info(
          'Add this to your app:\n${appSnippet(answers, project.appToken).trimRight()}');

    ui.header(6, 6, 'Test crash',
        'Sends a fake crash through your own AI, Jira and Slack.');
    if (!prompter.confirm('Send a test crash now?')) return 0;
    try {
      final outcome =
          await ui.spin('Sending test crash...', () => _localTestCrash(target));
      ui.states[0] = outcome.ok ? NodeState.ok : NodeState.fail;
      await ui.fill(List.of(ui.states));
      if (outcome.ok) {
        prompter.success(ui.ok(outcome.message));
        prompter.info(
            '  Slack:  channel ${outcome.slackChannel ?? answers.slackChannelId}');
      } else {
        prompter.error(ui.bad(outcome.message));
      }
      return outcome.ok ? 0 : 1;
    } on StateError catch (e) {
      prompter.error(ui.bad(e.message));
      return 1;
    }
  }

  /// Answers as a table; secrets only say they are set.
  static List<(String, String)> _recap(SetupAnswers a) => [
        ('Project', a.projectName),
        ('Ingest URL', '${a.basePath}${a.ingestPath}'),
        ('Port', '${a.port}'),
        ('AI', '${a.aiPreset}${a.aiModel == null ? '' : ' / ${a.aiModel}'}'),
        ('AI key', mask(a.aiApiKey)),
        ('Jira', '${a.jiraSite} / ${a.jiraProjectKey} (${a.jiraIssueType})'),
        ('Jira email', a.jiraEmail),
        ('Jira token', mask(a.jiraApiToken)),
        ('Slack channel', a.slackChannelId),
        ('Slack token', mask(a.slackBotToken)),
        ('Deploy', a.deployTarget.name),
      ];

  /// Same checks, answers and generator as the terminal flow, behind a page.
  Future<int> _runGui(
      Prompter prompter, ProjectGenerator generator, Directory target) async {
    final server = GuiServer(
      checks: _checks(),
      generator: generator,
      target: target,
      testCrash: _localTestCrash,
    );
    final url = await server.start();
    prompter.info('Setup page: $url\nIt stops when you press Finish.');
    await _open(url);
    await server.done;
    return 0;
  }

  Future<TestCrashOutcome> _localTestCrash(Directory target) =>
      sendLocalTestCrash(target, env: _env);

  /// Failing to open a browser is not an error: the URL is printed.
  static Future<void> _open(Uri url) async {
    final command = Platform.isMacOS
        ? ['open']
        : Platform.isWindows
            ? ['cmd', '/c', 'start', '']
            : ['xdg-open'];
    try {
      await Process.start(command.first, [...command.skip(1), '$url'],
          mode: ProcessStartMode.detached);
    } on ProcessException {
      return;
    }
  }
}
