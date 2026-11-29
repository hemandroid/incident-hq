@Tags(['slow'])
library;

import 'dart:io';

import 'package:incident_cli/src/generator.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('a generated project holds no code and passes the CLI test crash',
      () async {
    final tmp = Directory.systemTemp.createTempSync('gen_slow');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final target = Directory(p.join(tmp.path, 'out'));
    await ProjectGenerator().generate(fakeAnswers(), target);

    final entries = target.listSync(recursive: true);
    expect(entries.where((e) => e.path.endsWith('.dart')), isEmpty);
    expect(Directory(p.join(target.path, 'packages')).existsSync(), isFalse);

    final engine = await compileFakeEngine(tmp);
    final r = await Process.run('dart',
        ['run', 'bin/incident.dart', 'test-crash', '--dir', target.path],
        environment: {'INCIDENT_ENGINE_BINARY': engine});
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    expect(
        r.stdout,
        contains(
            '✓ Ticket filed: https://example.atlassian.net/browse/DEMO-1'));
  });
}
