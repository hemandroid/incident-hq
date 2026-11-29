/// Writes a fake-valued Docker server project for CI's image build:
/// `dart run test_e2e/generate_fixture.dart <dir>`, from packages/incident_cli.
library;

import 'dart:io';

import 'package:incident_cli/src/generator.dart';

import '../test/support.dart';

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('Usage: dart run test_e2e/generate_fixture.dart <dir>');
    exitCode = 64; // EX_USAGE
    return;
  }
  final target = Directory(args.single);
  final problem = targetProblem(target);
  if (problem != null) {
    stderr.writeln(problem);
    exitCode = 1;
    return;
  }
  final project = await ProjectGenerator()
      .generate(fakeAnswers(jiraCloudId: 'fake-cloud'), target);
  stdout.writeln('Wrote ${project.files.length} files to ${target.path}.');
}
