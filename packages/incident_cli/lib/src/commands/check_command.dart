import 'dart:io';

import 'package:args/command_runner.dart';

import '../checks.dart';
import '../product.dart';
import '../server_settings.dart';
import '../setup_answers.dart';
import '../ui.dart';

/// Re-runs the live checks against a generated server's own settings, e.g.
/// after rotating a key.
class CheckCommand extends Command<int> {
  CheckCommand(this._checks, {StringSink? out, Ui? ui})
      : _out = out ?? stdout,
        _ui = ui {
    argParser.addOption('dir',
        defaultsTo: '.', help: 'The server folder holding config.yaml/.env.');
  }

  final ConnectionChecks Function() _checks;
  final StringSink _out;
  final Ui? _ui;

  @override
  final name = 'check';
  @override
  String get description =>
      'Check the AI, Jira and Slack settings of a server folder live. '
      '(Run `$productName create` first.)';

  @override
  Future<int> run() async {
    final dir = argResults!['dir'] as String;
    final ui = _ui ?? Ui.detect(_out.writeln);
    final SetupAnswers answers;
    try {
      answers = SetupAnswers.fromEnvironment(loadServerSettings(dir));
    } on StateError catch (e) {
      _out.writeln(ui.bad(e.message));
      return 1;
    }
    final checks = _checks();
    var allOk = true;
    var node = 2;
    for (final (label, run) in [
      ('AI', checks.ai),
      ('Jira', checks.jira),
      ('Slack', checks.slack),
    ]) {
      final r = await ui.spin('Checking $label...', () => run(answers));
      allOk &= r.ok;
      ui.states[node++] = r.ok ? NodeState.ok : NodeState.fail;
      _out.writeln(
          '${r.ok ? ui.ok('$label:') : ui.bad('$label:')} ${r.message}');
    }
    ui.strip();
    return allOk ? 0 : 1;
  }
}
