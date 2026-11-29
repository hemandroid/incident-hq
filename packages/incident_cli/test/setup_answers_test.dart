import 'package:incident_cli/src/setup_answers.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('config and secret keys are exactly the documented sets', () {
    final a = fakeAnswers();
    expect(a.configValues().keys.toSet(), {
      'BASE_PATH', 'INGEST_PATH', 'PORT', 'AI_PRESET', 'AI_MODEL',
      'JIRA_BASE_URL', 'JIRA_CLOUD_ID', 'JIRA_PROJECT_KEY', 'JIRA_ISSUE_TYPE',
      'SLACK_CHANNEL_ID', 'RELEASES_DIR', 'DEDUPE', //
    });
    expect(a.configValues()['JIRA_BASE_URL'], 'https://example.atlassian.net');
    expect(a.secretValues('t').keys.toSet(), {
      'INGEST_APP_TOKEN',
      'JIRA_EMAIL',
      'JIRA_API_TOKEN',
      'SLACK_BOT_TOKEN',
      'AI_API_KEY',
    });
  });

  test('optional keys are absent when null and present when set', () {
    final none = fakeAnswers(aiModel: null, aiApiKey: null);
    expect(none.configValues(), isNot(contains('AI_MODEL')));
    expect(none.configValues(), isNot(contains('AI_ENDPOINT')));
    expect(none.configValues(), isNot(contains('JIRA_ASSIGNEE_ACCOUNT_ID')));
    expect(none.secretValues('t'), isNot(contains('AI_API_KEY')));
    final all = fakeAnswers(
      aiEndpoint: 'http://127.0.0.1:1/v1',
      assignee: 'acc-1',
    );
    expect(all.configValues()['AI_ENDPOINT'], 'http://127.0.0.1:1/v1');
    expect(all.configValues()['JIRA_ASSIGNEE_ACCOUNT_ID'], 'acc-1');
  });

  test('secrets never appear in configValues', () {
    final a = fakeAnswers();
    final config = a.configValues().values.join('\n');
    for (final s in a.secretValues('tok').values) {
      expect(config, isNot(contains(s)));
    }
  });

  test('json round trip', () {
    final a = fakeAnswers(
      aiEndpoint: 'http://127.0.0.1:1',
      assignee: 'acc-1',
      deployTarget: DeployTarget.render,
    );
    expect(SetupAnswers.fromJson(a.toJson()).toJson(), a.toJson());
  });

  test('environment round trip', () {
    final a = fakeAnswers(aiEndpoint: 'http://127.0.0.1:1', assignee: 'acc-1');
    final b = SetupAnswers.fromEnvironment({
      ...a.configValues(),
      ...a.secretValues('t'),
    });
    expect(b.toJson(), {...a.toJson(), 'projectName': 'server'});
  });

  test('missing answers throw naming every key', () {
    expect(
      () => SetupAnswers.fromEnvironment({}),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          allOf(
            contains('JIRA_EMAIL'),
            contains('SLACK_BOT_TOKEN'),
            contains('JIRA_BASE_URL'),
            isNot(contains('jiraSite')),
          ),
        ),
      ),
    );
  });

  test('a bad port fails with context, not a FormatException', () {
    final env = {
      ...fakeAnswers().configValues(),
      ...fakeAnswers().secretValues('t')
    };
    for (final bad in ['abc', '0', '70000']) {
      expect(
        () => SetupAnswers.fromEnvironment({...env, 'PORT': bad}),
        throwsA(isA<StateError>()),
        reason: bad,
      );
    }
  });

  group('invalid answers throw naming the key, never the value', () {
    Matcher namesOnly(String key, String value) => throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains(key), isNot(contains(value))),
          ),
        );
    Map<String, Object?> json(String key, Object value) =>
        {...fakeAnswers().toJson(), key: value};

    test('a newline cannot smuggle an extra .env line', () {
      const bad = 'fake\nINGEST_APP_TOKEN=attacker';
      expect(
        () => SetupAnswers.fromJson(json('slackBotToken', bad)),
        namesOnly('slackBotToken', 'attacker'),
      );
    });

    test('jiraSite must be a bare host', () {
      for (final bad in [
        'https://example.atlassian.net',
        'example.atlassian.net/x',
        'dev@evil.example',
      ]) {
        expect(
          () => SetupAnswers.fromJson(json('jiraSite', bad)),
          namesOnly('jiraSite', bad),
          reason: bad,
        );
      }
      expect(
        SetupAnswers.fromJson(json('jiraSite', '127.0.0.1:8080')).jiraSite,
        '127.0.0.1:8080',
      );
    });

    test('JIRA_BASE_URL with a path or user info is refused', () {
      final env = {
        ...fakeAnswers().configValues(),
        ...fakeAnswers().secretValues('t'),
      };
      for (final bad in [
        'https://example.atlassian.net/x',
        'https://u@example.atlassian.net',
        'http://127.0.0.1:8080',
      ]) {
        expect(
          () => SetupAnswers.fromEnvironment({...env, 'JIRA_BASE_URL': bad}),
          throwsA(isA<StateError>()
              .having((e) => e.message, 'message', contains('JIRA_BASE_URL'))),
          reason: bad,
        );
      }
      expect(
        () =>
            SetupAnswers.fromEnvironment({...env, 'JIRA_BASE_URL': 'http://['}),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('JIRA_BASE_URL'))),
      );
    });

    test('paths are normalised as the server does, then checked', () {
      for (final bad in ['/a b', '/a?x', '/a//b']) {
        expect(
          () => SetupAnswers.fromJson(json('basePath', bad)),
          namesOnly('basePath', bad),
          reason: bad,
        );
      }
      expect(
        () => SetupAnswers.fromJson(json('ingestPath', '/a b')),
        namesOnly('ingestPath', '/a b'),
      );
      expect(SetupAnswers.fromJson(json('basePath', 'api/v1/')).basePath,
          '/api/v1');
      expect(SetupAnswers.fromJson(json('basePath', '/')).basePath, '');
      expect(SetupAnswers.fromJson(json('ingestPath', 'crash/')).ingestPath,
          '/crash');
      final env = {
        ...fakeAnswers().configValues(),
        ...fakeAnswers().secretValues('t'),
      };
      expect(
        SetupAnswers.fromEnvironment({...env, 'INGEST_PATH': 'v1/ingest/'})
            .ingestPath,
        '/v1/ingest',
      );
    });

    test('project key, cloud id and deploy target must be plain tokens', () {
      expect(() => SetupAnswers.fromJson(json('jiraProjectKey', 'A" OR 1=1')),
          namesOnly('jiraProjectKey', 'OR'));
      expect(() => SetupAnswers.fromJson(json('jiraCloudId', '../x')),
          namesOnly('jiraCloudId', '../x'));
      expect(() => SetupAnswers.fromJson(json('deployTarget', 'heroku')),
          namesOnly('deployTarget', 'heroku'));
    });

    test('missing and invalid keys are reported together', () {
      final j = {...json('basePath', '/a b'), 'port': 'abc'}
        ..remove('jiraEmail');
      expect(
        () => SetupAnswers.fromJson(j),
        throwsA(isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains('jiraEmail'), contains('basePath'), contains('port'),
                isNot(contains('abc'))))),
      );
    });
  });
}
