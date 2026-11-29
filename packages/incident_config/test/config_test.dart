import 'dart:convert';

import 'package:incident_config/src/config.dart';
import 'package:test/test.dart';

/// A complete, valid environment map. Tests copy this and override or
/// remove individual keys rather than mutating `Platform.environment`.
Map<String, String> _validEnv() => {
      'INGEST_APP_TOKEN': 'ingest-secret-token',
      'JIRA_API_BASE': 'https://api.atlassian.com/ex/jira',
      'JIRA_CLOUD_ID': 'cloud-123',
      'JIRA_EMAIL': 'bot@example.com',
      'JIRA_API_TOKEN': 'jira-secret-token',
      'JIRA_PROJECT_KEY': 'SCRUM',
      'JIRA_BASE_URL': 'https://your-team.atlassian.net',
      'SLACK_BOT_TOKEN': 'slack-secret-token',
      'SLACK_CHANNEL_ID': 'C123',
      'SLACK_DM_USER_ID': 'U456',
      'AI_ENDPOINT': 'https://api.groq.com/openai/v1/chat/completions',
      'AI_API_KEY': 'ai-secret-key',
      'AI_MODEL': 'llama-3.3-70b',
    };

void main() {
  group('Config.fromMap required variables', () {
    test('builds successfully when every required variable is present', () {
      final config = Config.fromMap(_validEnv());
      expect(config.ingestAppToken, 'ingest-secret-token');
      expect(config.jiraProjectKey, 'SCRUM');
      expect(config.slackChannelId, 'C123');
      expect(config.aiModel, 'llama-3.3-70b');
    });

    test('the default Jira assignee is optional', () {
      expect(Config.fromMap(_validEnv()).jiraAssigneeAccountId, isNull);
      final withAssignee = Config.fromMap({
        ..._validEnv(),
        'JIRA_ASSIGNEE_ACCOUNT_ID': ' acc-moin ',
      });
      expect(withAssignee.jiraAssigneeAccountId, 'acc-moin');
    });

    test('the team needs both its field id and its id, or neither', () {
      final config = Config.fromMap({
        ..._validEnv(),
        'JIRA_TEAM_FIELD_ID': 'customfield_10001',
        'JIRA_TEAM_ID': 'team-uuid',
      });
      expect(config.jiraTeamFieldId, 'customfield_10001');
      expect(config.jiraTeamId, 'team-uuid');
      expect(
        () => Config.fromMap({..._validEnv(), 'JIRA_TEAM_ID': 'team-uuid'}),
        throwsStateError,
      );
    });

    test('throws StateError naming every missing variable at once', () {
      final env = _validEnv()
        ..remove('JIRA_API_TOKEN')
        ..remove('SLACK_CHANNEL_ID')
        ..remove('AI_API_KEY');

      try {
        Config.fromMap(env);
        fail('expected a StateError');
      } on StateError catch (e) {
        expect(e.message, contains('JIRA_API_TOKEN'));
        expect(e.message, contains('SLACK_CHANNEL_ID'));
        expect(e.message, contains('AI_API_KEY'));
        // Must not mention variables that were actually present.
        expect(e.message, isNot(contains('JIRA_PROJECT_KEY')));
      }
    });

    test('treats a variable set to the empty string as missing', () {
      final env = _validEnv()..['INGEST_APP_TOKEN'] = '';

      expect(
        () => Config.fromMap(env),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('INGEST_APP_TOKEN'),
          ),
        ),
      );
    });
  });

  group('Config.fromMap optional defaults', () {
    test('defaults AI_AUTH_HEADER to Authorization with a Bearer value', () {
      final config = Config.fromMap(_validEnv());
      expect(config.aiAuthHeader, 'Authorization');
      // MapEntry has no value equality, so compare the parts.
      expect(config.aiAuthHeaderEntry!.key, 'Authorization');
      expect(config.aiAuthHeaderEntry!.value, 'Bearer ai-secret-key');
    });

    test('Azure-style api-key header carries the bare key, not Bearer', () {
      final env = _validEnv()..['AI_AUTH_HEADER'] = 'api-key';
      final config = Config.fromMap(env);
      expect(config.aiAuthHeader, 'api-key');
      expect(config.aiAuthHeaderEntry!.key, 'api-key');
      expect(config.aiAuthHeaderEntry!.value, 'ai-secret-key');
    });

    test('AI_API_VERSION defaults to empty', () {
      expect(Config.fromMap(_validEnv()).aiApiVersion, '');
    });

    test('AI_API_VERSION is carried through when set', () {
      final env = _validEnv()..['AI_API_VERSION'] = '2024-06-01';
      expect(Config.fromMap(env).aiApiVersion, '2024-06-01');
    });

    test('JIRA_ISSUE_TYPE defaults to Bug', () {
      expect(Config.fromMap(_validEnv()).jiraIssueType, 'Bug');
    });

    test('JIRA_ISSUE_TYPE honours an override', () {
      final env = _validEnv()..['JIRA_ISSUE_TYPE'] = 'Incident';
      expect(Config.fromMap(env).jiraIssueType, 'Incident');
    });

    test('PORT defaults to 8787', () {
      expect(Config.fromMap(_validEnv()).port, 8787);
    });

    test('PORT honours a numeric override', () {
      final env = _validEnv()..['PORT'] = '9000';
      expect(Config.fromMap(env).port, 9000);
    });

    test('a non-numeric PORT fails loudly instead of silently defaulting', () {
      final env = _validEnv()..['PORT'] = 'not-a-number';
      expect(() => Config.fromMap(env), throwsStateError);
    });

    test('SOURCE_DIR is optional and stays null when unset or empty', () {
      expect(Config.fromMap(_validEnv()).sourceDir, isNull);
      final blank = _validEnv()..['SOURCE_DIR'] = '   ';
      expect(Config.fromMap(blank).sourceDir, isNull);
      final set = _validEnv()..['SOURCE_DIR'] = '/srv/checkout';
      expect(Config.fromMap(set).sourceDir, '/srv/checkout');
    });

    test('SYMBOLS_DIR defaults to build/symbols', () {
      expect(Config.fromMap(_validEnv()).symbolsDir, 'build/symbols');
    });
  });

  group('Config computed values', () {
    test('jiraApiRoot builds the REST v3 root from base + cloud id', () {
      final config = Config.fromMap(_validEnv());
      expect(
        config.jiraApiRoot,
        'https://api.atlassian.com/ex/jira/cloud-123/rest/api/3',
      );
    });

    test('jiraBasicAuth is a complete Authorization header value', () {
      final config = Config.fromMap(_validEnv());
      // The scheme must be included: the server sends this verbatim, and bare
      // base64 makes Jira treat the request as anonymous.
      expect(config.jiraBasicAuth, startsWith('Basic '));
      final decoded = utf8.decode(
        base64Decode(config.jiraBasicAuth.substring('Basic '.length)),
      );
      expect(decoded, 'bot@example.com:jira-secret-token');
    });
  });

  group('Config trimming', () {
    test('a trailing space on a value is stripped', () {
      // Invisible in an editor, and Jira answers a padded project key with
      // "the target project doesn't exist" — an error pointing nowhere near
      // the cause.
      final env = _validEnv()
        ..['JIRA_PROJECT_KEY'] = 'SCRUM '
        ..['AI_MODEL'] = '  qwen/qwen3.8-27b  ';
      final config = Config.fromMap(env);

      expect(config.jiraProjectKey, 'SCRUM');
      expect(config.aiModel, 'qwen/qwen3.8-27b');
    });

    test('a whitespace-only value counts as missing', () {
      final env = _validEnv()..['JIRA_API_TOKEN'] = '   ';

      expect(() => Config.fromMap(env), throwsStateError);
    });

    test('a port outside 1..65535 fails loudly', () {
      expect(
        () => Config.fromMap(_validEnv()..['PORT'] = '0'),
        throwsStateError,
      );
      expect(
        () => Config.fromMap(_validEnv()..['PORT'] = '99999'),
        throwsStateError,
      );
    });
  });

  group('Config.toString', () {
    test('never contains a secret value', () {
      final env = _validEnv()
        ..['INGEST_APP_TOKEN'] = 'FINDME_INGEST_9f8a'
        ..['JIRA_API_TOKEN'] = 'FINDME_JIRA_1234'
        ..['SLACK_BOT_TOKEN'] = 'FINDME_SLACK_5678'
        ..['AI_API_KEY'] = 'FINDME_AI_KEY_abcd';
      final rendered = Config.fromMap(env).toString();

      expect(rendered, isNot(contains('FINDME_INGEST_9f8a')));
      expect(rendered, isNot(contains('FINDME_JIRA_1234')));
      expect(rendered, isNot(contains('FINDME_SLACK_5678')));
      expect(rendered, isNot(contains('FINDME_AI_KEY_abcd')));
      // toString should still be useful for non-secret operational config.
      expect(rendered, contains('SCRUM'));
    });
  });

  group('Config v2', () {
    StateError failure(Map<String, String> env) {
      try {
        Config.fromMap(env);
      } on StateError catch (e) {
        return e;
      }
      fail('expected a StateError');
    }

    test('a preset supplies its endpoint', () {
      final env = _validEnv()
        ..remove('AI_ENDPOINT')
        ..['AI_PRESET'] = 'groq';
      expect(
        Config.fromMap(env).aiEndpoint,
        'https://api.groq.com/openai/v1/chat/completions',
      );
      expect(Config.fromMap(env).aiPreset, 'groq');
    });

    test('AI_ENDPOINT overrides the preset endpoint', () {
      final env = _validEnv()
        ..['AI_PRESET'] = 'groq'
        ..['AI_ENDPOINT'] = 'https://x.test/v1';
      expect(Config.fromMap(env).aiEndpoint, 'https://x.test/v1');
    });

    test('ollama needs no API key and sends no auth header', () {
      final env = _validEnv()
        ..remove('AI_API_KEY')
        ..remove('AI_ENDPOINT')
        ..['AI_PRESET'] = 'ollama';
      final config = Config.fromMap(env);
      expect(config.aiAuthHeaderEntry, isNull);
      expect(config.aiEndpoint, 'http://localhost:11434/v1/chat/completions');
    });

    test('preset none needs no AI keys', () {
      final env = _validEnv()
        ..remove('AI_ENDPOINT')
        ..remove('AI_API_KEY')
        ..remove('AI_MODEL')
        ..['AI_PRESET'] = 'none';
      final config = Config.fromMap(env);
      expect(config.aiEnabled, isFalse);
      expect(config.aiEndpoint, isNull);
      expect(config.aiModel, isNull);
    });

    test('custom preset requires AI_ENDPOINT', () {
      final env = _validEnv()..remove('AI_ENDPOINT');
      expect(failure(env).message, contains('AI_ENDPOINT'));
    });

    test('an unknown AI_PRESET is refused', () {
      expect(
        failure(_validEnv()..['AI_PRESET'] = 'bogus').message,
        contains('AI_PRESET'),
      );
    });

    test('JIRA_API_BASE defaults to the Atlassian gateway', () {
      final config = Config.fromMap(_validEnv()..remove('JIRA_API_BASE'));
      expect(
        config.jiraApiRoot,
        startsWith('https://api.atlassian.com/ex/jira/'),
      );
    });

    test('SLACK_API_BASE defaults to slack.com and accepts a local fake', () {
      expect(Config.fromMap(_validEnv()).slackApiBase, 'https://slack.com');
      expect(
        Config.fromMap(
          _validEnv()..['SLACK_API_BASE'] = 'http://127.0.0.1:9',
        ).slackApiBase,
        'http://127.0.0.1:9',
      );
    });

    test('SLACK_API_BASE refuses remote http, non-URLs and any path', () {
      for (final bad in [
        'http://slack.example.com',
        'ftp://x',
        'nonsense',
        'https://slack.com/',
        'https://slack.com/proxy',
        'https://slack.com?x=1',
      ]) {
        expect(
          failure(_validEnv()..['SLACK_API_BASE'] = bad).message,
          contains('SLACK_API_BASE'),
        );
      }
    });

    test('JIRA_PROJECT_KEY is validated as a Jira-shaped key', () {
      expect(
        failure(_validEnv()..['JIRA_PROJECT_KEY'] = 'sc ram').message,
        contains('JIRA_PROJECT_KEY'),
      );
    });

    test('SLACK_DM_USER_ID is optional', () {
      final config = Config.fromMap(_validEnv()..remove('SLACK_DM_USER_ID'));
      expect(config.slackDmUserId, isNull);
    });

    test('paths are normalised into routes', () {
      final config = Config.fromMap(
        _validEnv()
          ..['BASE_PATH'] = 'crash/'
          ..['INGEST_PATH'] = 'v1/ingest/',
      );
      expect(config.ingestRoute, '/crash/v1/ingest');
      expect(config.healthRoute, '/crash/health');
      final root = Config.fromMap(_validEnv()..['BASE_PATH'] = '/');
      expect(root.basePath, '');
      expect(root.ingestRoute, '/ingest');
      expect(root.healthRoute, '/health');
    });

    test('minidump settings default and derive the route', () {
      final config = Config.fromMap(_validEnv());
      expect(config.minidumpDir, 'minidumps');
      expect(config.minidumpStackwalk, 'minidump_stackwalk');
      expect(config.minidumpRoute, '/minidump');
      final prefixed = Config.fromMap(
        _validEnv()
          ..['BASE_PATH'] = '/crash'
          ..['MINIDUMP_DIR'] = 'dumps',
      );
      expect(prefixed.minidumpRoute, '/crash/minidump');
      expect(prefixed.toString(), contains('minidumpDir: dumps'));
      expect(prefixed.toString(), contains('minidumpStackwalk:'));
    });

    test('INGEST_PATH may not collide with the minidump route', () {
      for (final path in ['/minidump', '/v1/minidump']) {
        expect(
          () => Config.fromMap(_validEnv()..['INGEST_PATH'] = path),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              'INGEST_PATH must not resolve to the minidump route',
            ),
          ),
        );
      }
      final nested = Config.fromMap(_validEnv()..['INGEST_PATH'] = '/v1/x');
      expect(nested.minidumpRoute, '/v1/minidump');
    });

    test('RELEASES_DIR sets symbolsDir and releasesDir', () {
      final config = Config.fromMap(_validEnv()..['RELEASES_DIR'] = 'releases');
      expect(config.symbolsDir, 'releases');
      expect(config.releasesDir, 'releases');
      expect(Config.fromMap(_validEnv()).releasesDir, isNull);
    });

    test('RELEASES_DIR conflicts with SYMBOLS_DIR and SOURCE_DIR', () {
      for (final other in ['SYMBOLS_DIR', 'SOURCE_DIR']) {
        expect(
          () => Config.fromMap(
            _validEnv()
              ..['RELEASES_DIR'] = 'releases'
              ..[other] = 'x',
          ),
          throwsStateError,
        );
      }
    });

    test('DEDUPE defaults to jira; only jira and file are accepted', () {
      final config = Config.fromMap(_validEnv());
      expect(config.dedupeMode, 'jira');
      expect(config.dedupePath, '.incident-dedupe.json');
      expect(
        Config.fromMap(_validEnv()..['DEDUPE'] = 'file').dedupeMode,
        'file',
      );
      expect(
        failure(_validEnv()..['DEDUPE'] = 'memory').message,
        contains('DEDUPE'),
      );
    });

    test('rate limit defaults to 60 and must be at least 1', () {
      expect(Config.fromMap(_validEnv()).rateLimitPerMinute, 60);
      expect(
        failure(_validEnv()..['INGEST_RATE_LIMIT_PER_MINUTE'] = '0').message,
        contains('INGEST_RATE_LIMIT_PER_MINUTE'),
      );
    });

    test('toString shows the new settings but no secret', () {
      final rendered = Config.fromMap(
        _validEnv()
          ..['AI_API_KEY'] = 'sk-secret-1'
          ..['JIRA_API_TOKEN'] = 'jt-secret-2',
      ).toString();
      expect(rendered, isNot(contains('sk-secret-1')));
      expect(rendered, isNot(contains('jt-secret-2')));
      expect(rendered, contains('dedupeMode'));
      expect(rendered, contains('aiPreset'));
    });
  });

  group('Config.fromMap auto-assign', () {
    test('is off with no keys, and the map is empty', () {
      final config = Config.fromMap(_validEnv());
      expect(config.jiraAutoAssign, isFalse);
      expect(config.jiraTeamLeadAccountId, isNull);
      expect(config.jiraOwnerMap, isEmpty);
    });

    test('reads the switch, the team lead and the owner map', () {
      final config = Config.fromMap({
        ..._validEnv(),
        'JIRA_AUTO_ASSIGN': 'true',
        'JIRA_TEAM_LEAD_ACCOUNT_ID': 'lead-1',
        'JIRA_OWNER_MAP': '@Acme/Payments=acc-pay, Ana@Acme.com=712020:ana',
      });
      expect(config.jiraAutoAssign, isTrue);
      expect(config.jiraTeamLeadAccountId, 'lead-1');
      expect(config.jiraOwnerMap, {
        '@acme/payments': 'acc-pay',
        'ana@acme.com': '712020:ana',
      });
    });

    test('refuses a switch that is not true or false', () {
      expect(
        () => Config.fromMap({..._validEnv(), 'JIRA_AUTO_ASSIGN': 'yes'}),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('JIRA_AUTO_ASSIGN'))),
      );
    });

    test('refuses a malformed owner map while auto-assign is on', () {
      expect(
        () => Config.fromMap({
          ..._validEnv(),
          'JIRA_AUTO_ASSIGN': 'true',
          'JIRA_OWNER_MAP': '@acme/web=',
        }),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('JIRA_OWNER_MAP'))),
      );
    });

    test('ignores a malformed owner map with a warning while off', () {
      final config = Config.fromMap(
          {..._validEnv(), 'JIRA_OWNER_MAP': 'ana@acme.com=acc ana'});
      expect(config.jiraOwnerMap, isEmpty);
      expect(config.warnings, [contains('JIRA_OWNER_MAP')]);
      expect(config.warnings.single, isNot(contains('ana@acme.com')));
    });

    test('a valid config has no warnings', () {
      expect(Config.fromMap(_validEnv()).warnings, isEmpty);
    });

    test('toString shows the switch and never the owner map', () {
      final text = Config.fromMap({
        ..._validEnv(),
        'JIRA_AUTO_ASSIGN': 'true',
        'JIRA_OWNER_MAP': 'ana@acme.com=acc-ana',
      }).toString();
      expect(text, contains('jiraAutoAssign: true'));
      expect(text, isNot(contains('ana@acme.com')));
    });
  });

  group('regression settings', () {
    test('are off, with Relates links, by default', () {
      final config = Config.fromMap(_validEnv());
      expect(config.regressionDetection, isFalse);
      expect(config.jiraRegressionLinkType, 'Relates');
    });

    test('turn on and take a link type', () {
      final config = Config.fromMap({
        ..._validEnv(),
        'REGRESSION_DETECTION': 'on',
        'JIRA_REGRESSION_LINK_TYPE': 'Regression',
      });
      expect(config.regressionDetection, isTrue);
      expect(config.jiraRegressionLinkType, 'Regression');
    });

    test('refuse anything but on or off', () {
      expect(
        () => Config.fromMap({..._validEnv(), 'REGRESSION_DETECTION': 'yes'}),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'REGRESSION_DETECTION must be on or off, got "yes"',
          ),
        ),
      );
    });
  });
}
