import 'dart:io';

import 'package:incident_config/incident_config.dart';
import 'package:incident_cli/src/generator.dart';
import 'package:incident_cli/src/product.dart';
import 'package:incident_cli/src/setup_answers.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

const _base = [
  '.dockerignore', '.env', '.env.example', '.gitignore', 'Dockerfile', //
  'README.md',
  'config.yaml', 'releases/.gitkeep',
];

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('gen_test'));
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<GeneratedProject> gen(SetupAnswers a, [String name = 'out']) =>
      ProjectGenerator().generate(a, Directory(p.join(tmp.path, name)));

  test('docker file list is configuration only', () async {
    final g = await gen(fakeAnswers());
    expect(g.files, _base);
  });

  test('render adds render.yaml listing every secret key', () async {
    final a = fakeAnswers(deployTarget: DeployTarget.render);
    final g = await gen(a);
    expect(g.files, [..._base, 'render.yaml']..sort());
    final yaml = File(p.join(tmp.path, 'out/render.yaml')).readAsStringSync();
    for (final k in a.secretValues('t').keys) {
      expect(yaml, contains('- key: $k\n        sync: false'));
    }
  });

  test('app token is 43 url-safe chars and differs per generation', () async {
    final g1 = await gen(fakeAnswers(), 'a');
    final g2 = await gen(fakeAnswers(), 'b');
    expect(g1.appToken, matches(RegExp(r'^[A-Za-z0-9_-]{43}$')));
    expect(g1.appToken, isNot(g2.appToken));
    expect(
      File(p.join(tmp.path, 'a/.env')).readAsStringSync(),
      contains('INGEST_APP_TOKEN=${g1.appToken}'),
    );
  });

  test('.env mode is 600', () async {
    await gen(fakeAnswers());
    final mode = File(p.join(tmp.path, 'out/.env')).statSync().modeString();
    expect(mode, 'rw-------');
  }, skip: Platform.isWindows);

  test('.env.example has every key, empty', () async {
    final a = fakeAnswers();
    await gen(a);
    final lines = File(p.join(tmp.path, 'out/.env.example')).readAsLinesSync();
    expect(lines.first, '# Copy to .env and fill in. Never commit .env.');
    for (final k in a.secretValues('t').keys) {
      expect(lines, contains('$k='));
    }
  });

  test(
    'secrets stay out of config.yaml; .env and the engine are git-ignored',
    () async {
      final a = fakeAnswers();
      await gen(a);
      final cfg = File(p.join(tmp.path, 'out/config.yaml')).readAsStringSync();
      expect(cfg, isNot(contains('fake-token')));
      expect(
        File(p.join(tmp.path, 'out/.gitignore')).readAsLinesSync(),
        containsAll(['.env', '.engine/']),
      );
    },
  );

  test('.dockerignore keeps secrets and the engine out of the build', () async {
    await gen(fakeAnswers());
    final lines = File(p.join(tmp.path, 'out/.dockerignore')).readAsLinesSync();
    expect(lines,
        containsAll(['.env', '.env.*', '!.env.example', '.engine/', '.git/']));
  });

  test('Dockerfile starts from the published engine image', () async {
    await gen(fakeAnswers());
    final docker = File(p.join(tmp.path, 'out/Dockerfile')).readAsStringSync();
    final owner = publicRepo.isEmpty ? 'OWNER' : publicRepo.split('/').first;
    expect(docker, '''
# The server engine is published as a compiled image; this project adds only
# your settings and release symbols.
FROM ghcr.io/$owner/$productName-server:$engineVersion
COPY config.yaml /app/config.yaml
COPY releases/ /app/releases/
''');
  });

  test('README says how to run and deploy the compiled engine', () async {
    await gen(fakeAnswers());
    final readme = File(p.join(tmp.path, 'out/README.md')).readAsStringSync();
    expect(readme, contains('The server engine ships compiled'));
    expect(readme, contains('$productName engine fetch\n$productName run'));
    expect(readme, contains('docker build'));
  });

  test('non-empty target throws', () async {
    final dir = Directory(p.join(tmp.path, 'full'))..createSync();
    File(p.join(dir.path, 'x')).writeAsStringSync('x');
    expect(
      () => ProjectGenerator().generate(fakeAnswers(), dir),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'm',
          '${dir.path} is not empty. Choose a new folder.',
        ),
      ),
    );
  });

  test('missing cloud id throws', () {
    expect(
      () => gen(fakeAnswers(jiraCloudId: null)),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'm',
          'Run the Jira check first: the Jira cloud id is missing.',
        ),
      ),
    );
  });

  test('generated config loads and routes match the answers', () async {
    final a = fakeAnswers(basePath: '/hooks', ingestPath: '/crash');
    await gen(a);
    final config = Config.fromMap(
      loadEnvironment(
        configPath: p.join(tmp.path, 'out/config.yaml'),
        envPath: p.join(tmp.path, 'out/.env'),
        platformEnvironment: {},
      ),
    );
    expect(config.ingestRoute, '/hooks/crash');
  });

  test(
    'appSnippet builds the endpoint from host, base path and ingest path',
    () {
      final s = appSnippet(
        fakeAnswers(basePath: '/hooks'),
        'tok',
        host: 'https://h.example.com',
      );
      expect(s, contains("endpoint: 'https://h.example.com/hooks/ingest'"));
      expect(s, contains("appToken: 'tok'"));
    },
  );
}
