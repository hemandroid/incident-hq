import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:http/http.dart' as http;

import '../engine.dart';
import '../product.dart';

/// `engine fetch`: installs the compiled server engine for local runs.
class EngineCommand extends Command<int> {
  EngineCommand(http.Client client, {StringSink? out}) {
    addSubcommand(_FetchCommand(client, out ?? stdout));
  }

  @override
  final name = 'engine';
  @override
  final description = 'Manage the compiled server engine on this machine.';
}

class _FetchCommand extends Command<int> {
  _FetchCommand(this._client, this._out) {
    argParser.addOption('dir',
        defaultsTo: '.', help: 'The server folder to install the engine in.');
  }

  final http.Client _client;
  final StringSink _out;

  @override
  final name = 'fetch';
  @override
  String get description =>
      'Download server engine $engineVersion for this machine and check its '
      'SHA-256.';

  @override
  Future<int> run() async {
    final dir = argResults!['dir'] as String;
    try {
      final file = await Engine.fetch(Directory(dir),
          version: engineVersion, repo: publicRepo, client: _client);
      _out.writeln('✓ Server engine $engineVersion installed at ${file.path}.');
      return 0;
    } on StateError catch (e) {
      _out.writeln('✗ ${e.message}');
      return 1;
    }
  }
}
