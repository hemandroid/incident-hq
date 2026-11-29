import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:incident_cli/src/engine.dart';
import 'package:incident_cli/src/product.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late Directory tmp;
  late String fake;

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('engine_test');
    fake = await compileFakeEngine(tmp);
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));

  Directory project() => Directory.systemTemp.createTempSync('engine_project');

  test('publicRepo and engineVersion mirror product.yaml', () {
    final yaml = File('../../product.yaml').readAsStringSync();
    String field(String key) =>
        RegExp('^$key: *"?([^"\\s]*)"?', multiLine: true)
            .firstMatch(yaml)!
            .group(1)!;
    expect(publicRepo, field('public_repo'));
    expect(engineVersion, field('engine_version'));
  });

  group('locate', () {
    test('INCIDENT_ENGINE_BINARY wins when it is executable', () {
      final dir = project();
      addTearDown(() => dir.deleteSync(recursive: true));
      final fetched = File(p.join(dir.path, '.engine', engineVersion, 'server'))
        ..createSync(recursive: true);
      expect(
          Engine.locate(dir, env: {'INCIDENT_ENGINE_BINARY': fake}).path, fake);
      expect(Engine.locate(dir, env: {}).path, fetched.path);
    });

    test('a non-executable override falls back to the fetched engine', () {
      final dir = project();
      addTearDown(() => dir.deleteSync(recursive: true));
      final plain = File(p.join(dir.path, 'plain'))..writeAsStringSync('x');
      final fetched = File(p.join(dir.path, '.engine', engineVersion, 'server'))
        ..createSync(recursive: true);
      expect(
          Engine.locate(dir, env: {'INCIDENT_ENGINE_BINARY': plain.path}).path,
          fetched.path);
    }, skip: Platform.isWindows);

    test('no engine says how to get one', () {
      final dir = project();
      addTearDown(() => dir.deleteSync(recursive: true));
      expect(
        () => Engine.locate(dir, env: {}),
        throwsA(isA<EngineMissing>().having(
            (e) => e.message,
            'message',
            'The server engine is not installed. Run incident engine fetch '
                'in ${dir.path}, or set INCIDENT_ENGINE_BINARY.')),
      );
    });
  });

  group('fetch', () {
    final binary = utf8.encode('#!/bin/sh\necho engine\n');
    const platform = 'linux-x64';
    const asset = 'server-$platform';

    MockClient releases(String sums, {List<Uri>? seen}) =>
        MockClient((r) async {
          seen?.add(r.url);
          if (r.url.path.endsWith('/SHA256SUMS')) {
            return http.Response(sums, 200);
          }
          if (r.url.path.endsWith('/$asset')) {
            return http.Response.bytes(binary, 200);
          }
          return http.Response('', 404);
        });

    test('a matching hash installs the binary with mode 755', () async {
      final dir = project();
      addTearDown(() => dir.deleteSync(recursive: true));
      final seen = <Uri>[];
      final sums = 'deadbeef  server-other\n'
          '${sha256.convert(binary)}  $asset\n';
      final file = await Engine.fetch(dir,
          version: '1.2.3',
          repo: 'acme/incident',
          platform: platform,
          client: releases(sums, seen: seen));
      expect(file.path, p.join(dir.path, '.engine', '1.2.3', 'server'));
      expect(file.readAsBytesSync(), binary);
      expect(file.statSync().modeString(), 'rwxr-xr-x');
      expect(
          seen.map((u) => '$u'),
          containsAll([
            'https://github.com/acme/incident/releases/download/server-v1.2.3/$asset',
            'https://github.com/acme/incident/releases/download/server-v1.2.3/SHA256SUMS',
          ]));
    }, skip: Platform.isWindows);

    test('a wrong hash installs nothing', () async {
      final dir = project();
      addTearDown(() => dir.deleteSync(recursive: true));
      await expectLater(
        Engine.fetch(dir,
            version: '1.2.3',
            repo: 'acme/incident',
            platform: platform,
            client: releases('${'0' * 64}  $asset\n')),
        throwsA(isA<StateError>().having((e) => e.message, 'message',
            startsWith('The downloaded engine does not match SHA256SUMS.'))),
      );
      expect(Directory(p.join(dir.path, '.engine')).existsSync(), isFalse);
    });

    test('an empty repo says to set public_repo', () async {
      await expectLater(
        Engine.fetch(tmp, version: '1.2.3', repo: '', client: releases('')),
        throwsA(isA<StateError>().having((e) => e.message, 'message',
            'Set public_repo in product.yaml before fetching the engine.')),
      );
    });

    test('an unsupported platform downloads nothing and names the image',
        () async {
      final seen = <Uri>[];
      await expectLater(
        Engine.fetch(tmp,
            version: '1.2.3',
            repo: 'Acme/incident',
            platform: 'macos-x64',
            client: releases('', seen: seen)),
        throwsA(isA<StateError>().having(
            (e) => e.message,
            'message',
            'The server engine does not run on macos-x64. Supported: macOS '
                'on Apple silicon, Linux x64 and Linux arm64. On other '
                'machines, deploy the container image '
                'ghcr.io/acme/incident-server:1.2.3 instead.')),
      );
      expect(seen, isEmpty);
    });

    test('a missing release names the URL', () async {
      await expectLater(
        Engine.fetch(tmp,
            version: '9.9.9',
            repo: 'acme/incident',
            platform: platform,
            client: MockClient((_) async => http.Response('', 404))),
        throwsA(isA<StateError>().having((e) => e.message, 'message',
            contains('server-v9.9.9/$asset (HTTP 404)'))),
      );
    });
  });

  test('fake engine answers /ingest 200, as the real engine does', () async {
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = probe.port;
    await probe.close();
    final proc = await Process.start(fake, [], environment: {'PORT': '$port'});
    addTearDown(proc.kill);
    final c = HttpClient();
    addTearDown(c.close);
    for (var i = 0;; i++) {
      try {
        final req = await c.postUrl(Uri.parse('http://127.0.0.1:$port/ingest'));
        final res = await req.close();
        await res.drain<void>();
        expect(res.statusCode, 200);
        return;
      } on SocketException {
        if (i > 50) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });

  group('testCrash', () {
    test('parses a filed ticket', () async {
      final outcome = await Engine.testCrash(File(fake), tmp);
      expect(outcome.ok, isTrue);
      expect(outcome.message,
          'Ticket filed: https://example.atlassian.net/browse/DEMO-1');
      expect(outcome.ticketUrl, 'https://example.atlassian.net/browse/DEMO-1');
      expect(outcome.slackChannel, 'C0FAKE');
      expect(outcome.isRepeat, isFalse);
    });

    test('reads an explicit repeat flag over the message', () async {
      final o = await Engine.testCrash(File(fake), tmp,
          env: {'FAKE_ENGINE_REPEAT': '1'});
      expect(o.isRepeat, isTrue);
    });

    test('repeat false wins over a Same bug message', () async {
      final o = await Engine.testCrash(File(fake), tmp,
          env: {'FAKE_ENGINE_REPEAT': '0'});
      expect(o.isRepeat, isFalse);
    });

    test('passes on a failure message', () async {
      final outcome = await Engine.testCrash(File(fake), tmp,
          env: {'FAKE_ENGINE_FAIL': '1'});
      expect(outcome.ok, isFalse);
      expect(outcome.message,
          startsWith('Jira rejected the email or API token (HTTP 401).'));
    });

    test('garbage output is a failure that says what to do', () async {
      final script = File(p.join(tmp.path, 'garbage.sh'))
        ..writeAsStringSync('#!/bin/sh\necho not json\n');
      await Process.run('chmod', ['+x', script.path]);
      final outcome = await Engine.testCrash(script, tmp);
      expect(outcome.ok, isFalse);
      expect(outcome.message,
          'The server engine gave no result. Run incident engine fetch again.');
    }, skip: Platform.isWindows);
  });
}
