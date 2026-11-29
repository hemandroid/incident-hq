import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:http/http.dart' as http;
import 'package:incident_cli/src/checks.dart';
import 'package:incident_cli/src/commands/bundle_symbols_command.dart';
import 'package:incident_cli/src/commands/check_command.dart';
import 'package:incident_cli/src/commands/create_command.dart';
import 'package:incident_cli/src/commands/engine_command.dart';
import 'package:incident_cli/src/commands/run_command.dart';
import 'package:incident_cli/src/commands/test_crash_command.dart';
import 'package:incident_cli/src/generator.dart';
import 'package:incident_cli/src/product.dart';
import 'package:incident_cli/src/prompter.dart';
import 'package:mason_logger/mason_logger.dart' show overrideAnsiOutput;

Future<void> main(List<String> args) async {
  // One client for the whole run, closed at the end: idle keep-alive sockets
  // would otherwise hold the process open for about 15 s.
  final client = http.Client();
  ConnectionChecks checks() => ConnectionChecks(client);
  final runner = CommandRunner<int>(
    productName,
    'Set up, check and test your own $productName server.',
  )
    ..addCommand(CreateCommand(checks, MasonPrompter.new, ProjectGenerator.new))
    ..addCommand(CheckCommand(checks))
    ..addCommand(BundleSymbolsCommand())
    ..addCommand(TestCrashCommand(client))
    ..addCommand(EngineCommand(client))
    ..addCommand(RunCommand());
  try {
    // mason_logger ignores NO_COLOR, so the same rule as Ui.detect goes here.
    final noColor = (Platform.environment['NO_COLOR'] ?? '').isNotEmpty ||
        Platform.environment['TERM'] == 'dumb';
    exitCode = await overrideAnsiOutput(
            !noColor && stdout.hasTerminal, () => runner.run(args)) ??
        0;
  } on UsageException catch (e) {
    stderr.writeln(e);
    exitCode = 64; // EX_USAGE
  } finally {
    client.close();
  }
}
