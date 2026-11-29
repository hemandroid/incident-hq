/// Writes an incident server project from the wizard's answers: settings,
/// secrets and a Dockerfile only. The engine ships compiled, never as source.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:incident_config/incident_config.dart' show chmodPrivate;
import 'package:path/path.dart' as p;

import 'setup_answers.dart';
import 'templates.dart' as t;

export 'templates.dart' show appSnippet;

/// Why [target] cannot take a new project, or null when it can.
String? targetProblem(Directory target) =>
    target.existsSync() && target.listSync().isNotEmpty
        ? '${target.path} is not empty. Choose a new folder.'
        : null;

/// Folder names like `my-server` are not Dart package names.
String packageNameFor(String folder) {
  final name = folder.toLowerCase().replaceAll(RegExp('[^a-z0-9_]'), '_');
  return RegExp('^[a-z]').hasMatch(name) ? name : 'server_$name';
}

/// 32 random bytes, base64url without padding: 43 characters.
String newSecretToken(Random random) => base64Url
    .encode(List.generate(32, (_) => random.nextInt(256)))
    .replaceAll('=', '');

class GeneratedProject {
  GeneratedProject({required this.appToken, required this.files});
  final String appToken;

  /// Relative to the project folder, sorted, `/` separators.
  final List<String> files;
}

class ProjectGenerator {
  ProjectGenerator({Random? random}) : _random = random ?? Random.secure();

  final Random _random;

  Future<GeneratedProject> generate(
    SetupAnswers answers,
    Directory target,
  ) async {
    final problem = targetProblem(target);
    if (problem != null) throw StateError(problem);
    if (answers.jiraCloudId == null) {
      throw StateError(
        'Run the Jira check first: the Jira cloud id is missing.',
      );
    }
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(answers.projectName)) {
      throw StateError(
        'Project name "${answers.projectName}" must be a Dart package name '
        '(lowercase letters, digits, underscores).',
      );
    }

    final appToken = newSecretToken(_random);
    final secrets = answers.secretValues(appToken);

    void write(String rel, String content) {
      final file = File(p.join(target.path, rel));
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
    }

    target.createSync(recursive: true);
    _writePrivate(File(p.join(target.path, '.env')), t.dotenv(secrets));
    write('.env.example', t.dotenvExample(secrets));
    write('.gitignore', t.gitignore);
    write('Dockerfile', t.dockerfile);
    write('.dockerignore', t.dockerignore);
    write('README.md', t.readme(answers, appToken));
    write('config.yaml', t.configYaml(answers.configValues()));
    write('releases/.gitkeep', '');
    if (answers.deployTarget == DeployTarget.render) {
      write('render.yaml', t.renderYaml(answers, secrets.keys));
    }

    final files = [
      for (final e in target.listSync(recursive: true).whereType<File>())
        p.posix.joinAll(p.split(p.relative(e.path, from: target.path))),
    ]..sort();
    return GeneratedProject(appToken: appToken, files: files);
  }

  /// Mode 600 before the first secret byte lands (see [chmodPrivate]).
  static void _writePrivate(File file, String content) {
    file.createSync();
    chmodPrivate(file.path, 0x180); // 0600
    file.writeAsStringSync(content);
  }
}
