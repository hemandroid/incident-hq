import 'dart:io';

import 'package:incident_config/src/environment_loader.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  late String yamlPath;
  late String envPath;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('env_loader_test');
    yamlPath = '${dir.path}/config.yaml';
    envPath = '${dir.path}/.env';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Map<String, String> load([Map<String, String> platform = const {}]) =>
      loadEnvironment(
        configPath: yamlPath,
        envPath: envPath,
        platformEnvironment: platform,
      );

  test('reads config.yaml, turning numbers into text', () {
    File(yamlPath).writeAsStringSync('PORT: 8787\nJIRA_PROJECT_KEY: SCRUM\n');
    expect(load(), {'PORT': '8787', 'JIRA_PROJECT_KEY': 'SCRUM'});
  });

  test('.env overrides config.yaml, platform overrides .env', () {
    File(yamlPath).writeAsStringSync('A: yaml\nB: yaml\nC: yaml\n');
    File(envPath).writeAsStringSync('B=env\nC=env\n');
    expect(load({'C': 'platform'}), {'A': 'yaml', 'B': 'env', 'C': 'platform'});
  });

  test('.env syntax: quotes, export, comments, blanks, no expansion', () {
    File(envPath).writeAsStringSync(
      '# comment\n\nexport A=1\nB="two words"\nC=\'single\'\nD=\$A\nE="mixed\'\n',
    );
    expect(load(), {
      'A': '1',
      'B': 'two words',
      'C': 'single',
      'D': '\$A',
      'E': '"mixed\'',
    });
  });

  test('a list or map value in config.yaml is refused', () {
    File(yamlPath).writeAsStringSync('KEY:\n  - a\n  - b\n');
    expect(
      load,
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          'config.yaml: KEY must be a single value',
        ),
      ),
    );
  });

  test(
    'malformed config.yaml fails as StateError without quoting the file',
    () {
      File(
        yamlPath,
      ).writeAsStringSync('JIRA_API_TOKEN: fake-secret-value\nKEY: [\n');
      expect(
        load,
        throwsA(
          isA<StateError>()
              .having((e) => e.message, 'message', startsWith(yamlPath))
              .having(
                (e) => e.message,
                'message',
                isNot(contains('fake-secret-value')),
              ),
        ),
      );
    },
  );

  test('an unreadable .env fails as StateError naming the file', () {
    File(envPath).writeAsStringSync('A=1\n');
    Process.runSync('chmod', ['000', envPath]);
    expect(
      load,
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          startsWith(envPath),
        ),
      ),
    );
  });

  test('a .env line without = names its line number', () {
    File(envPath).writeAsStringSync('A=1\nBROKEN\n');
    expect(
      load,
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          '.env line 2 has no "="',
        ),
      ),
    );
  });

  test('missing files return the platform map', () {
    expect(load({'X': 'y'}), {'X': 'y'});
  });
}
