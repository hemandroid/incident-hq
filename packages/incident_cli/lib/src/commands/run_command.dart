import 'dart:io';

import 'package:args/command_runner.dart';

import '../engine.dart';
import '../product.dart';

/// Starts the compiled engine in a server folder; it reads config.yaml and
/// .env from there, as it does in its container.
class RunCommand extends Command<int> {
  RunCommand({StringSink? out, Map<String, String>? env})
      : _out = out ?? stdout,
        _env = env {
    argParser.addOption('dir',
        defaultsTo: '.', help: 'The server folder holding config.yaml/.env.');
  }

  final StringSink _out;
  final Map<String, String>? _env;

  @override
  final name = 'run';
  @override
  String get description => 'Run your $productName server on this machine.';

  @override
  Future<int> run() async {
    final dir = Directory(argResults!['dir'] as String);
    final File binary;
    try {
      binary = Engine.locate(dir, env: _env);
    } on EngineMissing catch (e) {
      _out.writeln('✗ ${e.message}');
      return 1;
    }
    final server = await Process.start(binary.path, const [],
        workingDirectory: dir.path, mode: ProcessStartMode.inheritStdio);
    return server.exitCode;
  }
}
