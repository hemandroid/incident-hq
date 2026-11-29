import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';

import '../rename_lib.dart';

void w(Directory r, String p, List<int> bytes) {
  File('${r.path}/$p')
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes);
}

void ws(Directory r, String p, String s) => w(r, p, s.codeUnits);
String rs(Directory r, String p) => File('${r.path}/$p').readAsStringSync();
bool ex(Directory r, String p) =>
    File('${r.path}/$p').existsSync() || Directory('${r.path}/$p').existsSync();

Map<String, Uint8List> snapshot(Directory r) => {
      for (final f in r.listSync(recursive: true).whereType<File>())
        f.path: f.readAsBytesSync(),
    };

void main() {
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync('rename_test');
    ws(root, 'packages/incident_sdk/pubspec.yaml', 'name: incident_sdk\n');
    ws(
      root,
      'packages/incident_cli/pubspec.yaml',
      'executables:\n  incident: incident\n',
    );
    ws(root, 'packages/incident_cli/bin/incident.dart', 'void main() {}\n');
    ws(
      root,
      'packages/incident_cli/lib/src/product.dart',
      "const productName = 'incident';\n",
    );
    ws(
      root,
      'lib/main.dart',
      "import 'package:incident_sdk/incident_sdk.dart';\n"
          'class Incident {}\n// incident report\n'
          'final s = IncidentSDK.init(); // MyIncidentSDK, IncidentSDKs\n'
          "const ch = MethodChannel('dev.incident/crash');\n"
          'const d = "incident_server";\n',
    );
    ws(
      root,
      'docs/a.md',
      '`incident create my_server` and run incident check\n'
          'many incidents; incident_sdk_x my_incident_sdk\n',
    );
    w(
      root,
      'packages/incident_server/lib/src/f.dart',
      "import 'package:incident_server/x.dart';\n\x00\n".codeUnits,
    );
    ws(root, 'dart_defines.local.json', '{"a":"incident_sdk"}');
    ws(root, '.env', 'incident_cli=1');
    ws(root, '.env.example', 'X=incident_cli');
    ws(root, 'tool/rename_lib.dart', "// incident_sdk\n");
    ws(root, 'tool/rename.dart', "// incident_sdk\n");
    ws(root, 'tool/test/rename_test.dart', "// incident_sdk\n");
    // Skipped by the walk; must still leave the old directory.
    ws(root, 'packages/incident_sdk/.dart_tool/x', 'cache');
    ws(root, 'packages/incident_sdk/build/y', 'out');
    Link('${root.path}/packages/incident_sdk/latest').createSync('build/y');
    // Android / Kotlin shapes.
    ws(
      root,
      'android/incident-android/build.gradle.kts',
      'android { namespace = "dev.incident.sdk" }\n'
          'artifact: incident-android, incident-sdk\n',
    );
    ws(
      root,
      'android/incident-android/src/main/kotlin/dev/incident/sdk/A.kt',
      'package dev.incident.sdk\nimport dev.incident.sdk.B\n// incident report\n',
    );
    ws(
      root,
      'android/incident-android/src/main/kotlin/dev/incident/sdk/B.kt',
      'class B\n',
    );
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('dry run (planRename) leaves the tree byte-identical', () {
    final before = snapshot(root);
    final plan = planRename(root, 'incident', 'mayday');
    expect(plan.changedFiles, isNotEmpty);
    expect(snapshot(root).keys, before.keys);
    for (final k in before.keys) {
      expect(File(k).readAsBytesSync(), before[k]);
    }
  });

  test('same name gives an empty plan', () {
    expect(planRename(root, 'incident', 'incident').isEmpty, isTrue);
  });

  test('rename applies moves and content rules', () async {
    final secrets = {
      'dart_defines.local.json': File(
        '${root.path}/dart_defines.local.json',
      ).readAsBytesSync(),
      '.env': File('${root.path}/.env').readAsBytesSync(),
    };
    final plan = planRename(root, 'incident', 'mayday');
    expect(plan.movedPaths['packages/incident_sdk'], 'packages/mayday_sdk');
    expect(
      plan.movedPaths['packages/incident_server'],
      'packages/mayday_server',
    );
    await applyRename(root, plan, 'incident', 'mayday');

    expect(ex(root, 'packages/mayday_sdk/pubspec.yaml'), isTrue);
    expect(ex(root, 'packages/incident_sdk'), isFalse);
    expect(rs(root, 'packages/mayday_sdk/.dart_tool/x'), 'cache');
    expect(rs(root, 'packages/mayday_sdk/latest'), 'out');
    expect(ex(root, 'packages/mayday_cli/bin/mayday.dart'), isTrue);
    expect(ex(root, 'packages/mayday_server/lib/src/f.dart'), isTrue);
    expect(rs(root, 'packages/mayday_sdk/pubspec.yaml'), 'name: mayday_sdk\n');
    expect(
      rs(root, 'packages/mayday_cli/pubspec.yaml'),
      'executables:\n  mayday: mayday\n',
    );
    expect(
      rs(root, 'packages/mayday_cli/lib/src/product.dart'),
      "const productName = 'mayday';\n",
    );

    final main = rs(root, 'lib/main.dart');
    expect(main, contains("package:mayday_sdk/mayday_sdk.dart"));
    expect(main, contains('class Mayday {}'));
    expect(main, contains('// mayday report'));
    expect(main, contains('MaydaySDK.init()'));
    expect(main, contains('MyMaydaySDK, MaydaySDKs'));
    expect(main, contains("'dev.mayday/crash'"));
    expect(main, contains('"mayday_server"'));

    final md = rs(root, 'docs/a.md');
    expect(md, contains('`mayday create my_server`'));
    expect(md, contains('run mayday check'));
    // Prose keeps the plain word; names in prose are renamed.
    expect(md, contains('many incidents'));
    expect(md, contains('mayday_sdk_x my_mayday_sdk'));

    final nul = File(
      '${root.path}/packages/mayday_server/lib/src/f.dart',
    ).readAsBytesSync();
    expect(nul.where((b) => b == 0).length, 1);
    expect(nul, isNotEmpty);
    expect(
      rs(root, 'packages/mayday_server/lib/src/f.dart'),
      contains("package:mayday_server/x.dart"),
    );

    expect(
      File('${root.path}/dart_defines.local.json').readAsBytesSync(),
      secrets['dart_defines.local.json'],
    );
    expect(File('${root.path}/.env').readAsBytesSync(), secrets['.env']);
    expect(rs(root, '.env.example'), 'X=mayday_cli');
    // The rename tool's own files are never touched.
    for (final f in [
      'tool/rename_lib.dart',
      'tool/rename.dart',
      'tool/test/rename_test.dart',
    ]) {
      expect(rs(root, f), '// incident_sdk\n', reason: f);
    }
  });

  test(
    'Android names: namespace, packages, artifacts, kotlin folders',
    () async {
      final plan = planRename(root, 'incident', 'nidan');
      await applyRename(root, plan, 'incident', 'nidan');
      final g = rs(root, 'android/nidan-android/build.gradle.kts');
      expect(g, contains('namespace = "dev.nidan.sdk"'));
      expect(g, contains('nidan-android, nidan-sdk'));
      const k = 'android/nidan-android/src/main/kotlin/dev/nidan/sdk';
      expect(
        rs(root, '$k/A.kt'),
        'package dev.nidan.sdk\nimport dev.nidan.sdk.B\n// nidan report\n',
      );
      expect(ex(root, '$k/B.kt'), isTrue);
      expect(ex(root, 'android/incident-android'), isFalse);
    },
  );

  test('engine and run subcommands are renamed in docs', () async {
    ws(root, 'docs/cli.md',
        'incident engine fetch\nincident run\n`incident run`\n');
    final plan = planRename(root, 'incident', 'mayday');
    await applyRename(root, plan, 'incident', 'mayday');
    expect(
      rs(root, 'docs/cli.md'),
      'mayday engine fetch\nmayday run\n`mayday run`\n',
    );
  });

  test('open-core files: shared config, tool/, env variables', () async {
    ws(root, 'packages/incident_config/pubspec.yaml',
        'name: incident_config\n');
    ws(
      root,
      'tool/export/public_manifest.yaml',
      'forbidden_paths:\n  - packages/incident_server/\n'
          'forbidden_tokens:\n  - incident_server\n  - IncidentQueue\n',
    );
    ws(root, 'tool/engine/build_engine.sh', 'cd packages/incident_server\n');
    ws(root, 'tool/export/pubspec.yaml', 'name: incident_export\n');
    ws(
      root,
      'packages/incident_cli/lib/src/engine.dart',
      "import 'package:incident_config/incident_config.dart';\n"
          "const v = 'INCIDENT_ENGINE_BINARY';\n"
          r"const m = 'set INCIDENT_ENGINE_BINARY.\nINCIDENT_APP_TOKEN';"
          '\n'
          "const h = 'incident engine fetch && incident run';\n"
          '// INCIDENTAL, DEMO_INCIDENT_ENDPOINT\n'
          r"const u = 'Usage:\nincident run\nincident_sdk';"
          '\n',
    );
    ws(
      root,
      'android/incident-android-ndk/consumer-rules.pro',
      '-keep class dev.incident.android.ndk.IncidentNative\n',
    );
    ws(
      root,
      'examples/ios/Demo.xcodeproj/project.pbxproj',
      'PRODUCT_BUNDLE_IDENTIFIER = dev.incident.demo.ios;\n'
          'productName = IncidentApple;\n',
    );
    ws(root, 'examples/macos/AppInfo.xcconfig',
        'ID = dev.incident.flutterNimbus\n');
    ws(root, 'examples/a/dart_defines.example.json',
        '{"INCIDENT_ENDPOINT": ""}');
    ws(root, 'examples/a/Config.local.xcconfig.example',
        'INCIDENT_APP_TOKEN = replace-me\n');
    ws(root, 'examples/a/Config.local.xcconfig',
        'INCIDENT_APP_TOKEN = s3cret\n');
    ws(root, 'examples/a/.env.local.example', 'INCIDENT_APP_TOKEN=\n');
    ws(root, 'cpp/include/incident_native.h',
        '#ifndef INCIDENT_NATIVE_H_\n#define INCIDENT_NATIVE_OK 0\n');

    final plan = planRename(root, 'incident', 'mayday');
    expect(
      plan.movedPaths['packages/incident_config'],
      'packages/mayday_config',
    );
    await applyRename(root, plan, 'incident', 'mayday');

    expect(rs(root, 'packages/mayday_config/pubspec.yaml'),
        'name: mayday_config\n');
    expect(
      rs(root, 'tool/export/public_manifest.yaml'),
      'forbidden_paths:\n  - packages/mayday_server/\n'
      'forbidden_tokens:\n  - mayday_server\n  - MaydayQueue\n',
    );
    expect(rs(root, 'tool/export/pubspec.yaml'), 'name: mayday_export\n');
    expect(
        rs(root, 'tool/engine/build_engine.sh'), 'cd packages/mayday_server\n');
    final e = rs(root, 'packages/mayday_cli/lib/src/engine.dart');
    expect(e, contains('package:mayday_config/mayday_config.dart'));
    expect(e, contains("'MAYDAY_ENGINE_BINARY'"));
    expect(e, contains(r'set MAYDAY_ENGINE_BINARY.\nMAYDAY_APP_TOKEN'));
    expect(e, contains("'mayday engine fetch && mayday run'"));
    expect(e, contains('// INCIDENTAL, DEMO_MAYDAY_ENDPOINT'));
    expect(e, contains(r"'Usage:\nmayday run\nmayday_sdk'"));
    expect(rs(root, 'android/mayday-android-ndk/consumer-rules.pro'),
        '-keep class dev.mayday.android.ndk.MaydayNative\n');
    expect(
      rs(root, 'examples/ios/Demo.xcodeproj/project.pbxproj'),
      'PRODUCT_BUNDLE_IDENTIFIER = dev.mayday.demo.ios;\n'
      'productName = MaydayApple;\n',
    );
    expect(rs(root, 'examples/macos/AppInfo.xcconfig'),
        'ID = dev.mayday.flutterNimbus\n');
    expect(rs(root, 'examples/a/dart_defines.example.json'),
        '{"MAYDAY_ENDPOINT": ""}');
    expect(rs(root, 'examples/a/Config.local.xcconfig.example'),
        'MAYDAY_APP_TOKEN = replace-me\n');
    expect(rs(root, 'examples/a/.env.local.example'), 'MAYDAY_APP_TOKEN=\n');
    expect(rs(root, 'examples/a/Config.local.xcconfig'),
        'INCIDENT_APP_TOKEN = s3cret\n');
    expect(rs(root, 'cpp/include/mayday_native.h'),
        '#ifndef MAYDAY_NATIVE_H_\n#define MAYDAY_NATIVE_OK 0\n');
  });

  test('full depth: classes, files, variables, prose kept', () async {
    ws(
      root,
      'packages/incident_sdk/lib/src/incident_queue.dart',
      'class IncidentQueue { final Incident incident; '
          'List<Incident> incidents = []; String incidentJson = ""; '
          'void onIncidentQueued() {} }\n'
          '// incidental, coincident, INCIDENTAL\n',
    );
    ws(
      root,
      'docs/guide.md',
      '# Incident flow\n\n'
          'An incident is filed. Incidents repeat. See `IncidentQueue` and '
          'incident_queue.dart, or [the guide](docs/incident-flow.md).\n\n'
          '```dart\nfinal incident = Incident();\n```\n',
    );
    ws(root, 'docs/incident-flow.md', 'x\n');
    final plan = planRename(root, 'incident', 'my_tool');
    await applyRename(root, plan, 'incident', 'my_tool');
    expect(
      rs(root, 'packages/my_tool_sdk/lib/src/my_tool_queue.dart'),
      'class MyToolQueue { final MyTool my_tool; '
      'List<MyTool> my_tools = []; String myToolJson = ""; '
      'void onMyToolQueued() {} }\n'
      '// incidental, coincident, INCIDENTAL\n',
    );
    expect(ex(root, 'packages/incident_sdk'), isFalse);
    expect(
      rs(root, 'docs/guide.md'),
      '# Incident flow\n\n'
      'An incident is filed. Incidents repeat. See `MyToolQueue` and '
      'my_tool_queue.dart, or [the guide](docs/my_tool-flow.md).\n\n'
      '```dart\nfinal my_tool = MyTool();\n```\n',
    );
    expect(ex(root, 'docs/my_tool-flow.md'), isTrue);
  });

  test('Maven group, native and Apple names', () async {
    ws(root, 'android/build.gradle.kts',
        'allprojects { group = "dev.incident" }\n');
    ws(
        root,
        'android/incident-android/build.gradle.kts',
        'coordinates("dev.incident", "incident-android", libraryVersion)\n'
            'dev.incidental.x\n');
    ws(root, 'examples/android_nimbus/app/build.gradle.kts',
        'implementation("dev.incident:incident-android:0.1.0")\n');
    ws(root, 'cpp/CMakeLists.txt',
        'project(incident_native VERSION 0.1.0 LANGUAGES C CXX)\n');
    ws(root, 'ports/incident-native/vcpkg.json',
        '{"name": "incident-native"}\n');
    ws(root, 'IncidentApple.podspec', "s.name = 'IncidentApple'\n");
    ws(root, 'ios/Sources/IncidentApple/IncidentSDK.swift',
        'public enum IncidentSDK {}\n');
    ws(root, 'ios/Tests/IncidentAppleTests/X.swift',
        '@testable import IncidentApple\n');
    ws(root, 'ios/Tests/IncidentSDKTests/Y.swift', 'class IncidentSDKTests\n');
    ws(root, 'ios/Sources/IncidentCrashProbe/main.swift', 'print(1)\n');
    ws(
      root,
      'Package.swift',
      '"IncidentApple", "IncidentAppleTests", "IncidentCrashProbe", '
          'path: "ios/Sources/IncidentApple", IncidentApplesauce\n',
    );
    ws(root, 'android/local.properties', 'x=dev.incident\n');

    final plan = planRename(root, 'incident', 'acme');
    expect(plan.changedFiles, contains('android/build.gradle.kts'));
    expect(plan.changedFiles,
        contains('examples/android_nimbus/app/build.gradle.kts'));
    expect(plan.changedFiles, isNot(contains('android/local.properties')));
    await applyRename(root, plan, 'incident', 'acme');

    expect(rs(root, 'android/build.gradle.kts'), contains('"dev.acme"'));
    expect(
      rs(root, 'android/acme-android/build.gradle.kts'),
      'coordinates("dev.acme", "acme-android", libraryVersion)\n'
      'dev.incidental.x\n',
    );
    expect(rs(root, 'examples/android_nimbus/app/build.gradle.kts'),
        contains('"dev.acme:acme-android:0.1.0"'));
    expect(rs(root, 'cpp/CMakeLists.txt'), contains('project(acme_native '));
    expect(rs(root, 'ports/acme-native/vcpkg.json'), contains('"acme-native"'));
    expect(ex(root, 'ports/incident-native'), isFalse);
    expect(rs(root, 'AcmeApple.podspec'), "s.name = 'AcmeApple'\n");
    expect(ex(root, 'IncidentApple.podspec'), isFalse);
    expect(rs(root, 'ios/Sources/AcmeApple/AcmeSDK.swift'),
        'public enum AcmeSDK {}\n');
    expect(rs(root, 'ios/Tests/AcmeAppleTests/X.swift'),
        '@testable import AcmeApple\n');
    expect(rs(root, 'ios/Tests/AcmeSDKTests/Y.swift'), 'class AcmeSDKTests\n');
    expect(ex(root, 'ios/Sources/AcmeCrashProbe/main.swift'), isTrue);
    expect(
      rs(root, 'Package.swift'),
      '"AcmeApple", "AcmeAppleTests", "AcmeCrashProbe", '
      'path: "ios/Sources/AcmeApple", AcmeApplesauce\n',
    );
    expect(rs(root, 'android/local.properties'), 'x=dev.incident\n');
  });

  test('existing destination is refused before any write', () {
    ws(root, 'packages/mayday_sdk/pubspec.yaml', 'name: theirs\n');
    final before = snapshot(root);
    expect(
      () => planRename(root, 'incident', 'mayday'),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('packages/mayday_sdk already exists'),
        ),
      ),
    );
    expect(snapshot(root).keys, before.keys);
    expect(rs(root, 'packages/mayday_sdk/pubspec.yaml'), 'name: theirs\n');
  });

  group('CLI', () {
    final script = '${Directory.current.path}/rename.dart';
    Future<ProcessResult> run(List<String> args, String yaml) {
      ws(root, 'product.yaml', yaml);
      return Process.run(
        Platform.resolvedExecutable,
        ['run', script, ...args],
        workingDirectory: root.path,
      );
    }

    test('invalid name exits 64', () async {
      final r = await run([], 'name: Bad-Name\ncurrent: incident\n');
      expect(r.exitCode, 64);
      expect(ex(root, 'packages/incident_sdk'), isTrue);
    });

    test('unknown flag exits 64 and renames nothing', () async {
      final r = await run(['--dryrun'], 'name: mayday\ncurrent: incident\n');
      expect(r.exitCode, 64);
      expect(r.stderr, contains('Usage:'));
      expect(ex(root, 'packages/incident_sdk/pubspec.yaml'), isTrue);
      expect(ex(root, 'packages/mayday_sdk'), isFalse);
      expect(rs(root, 'product.yaml'), contains('current: incident'));
    });

    test('missing current exits 64', () async {
      final r = await run([], 'name: mayday\n');
      expect(r.exitCode, 64);
    });

    test('same name prints Nothing to rename.', () async {
      final r = await run([], 'name: incident\ncurrent: incident\n');
      expect(r.exitCode, 0);
      expect(r.stdout, contains('Nothing to rename.'));
    });

    test('--dry-run changes nothing, product.yaml included', () async {
      ws(root, 'product.yaml', 'name: mayday\ncurrent: incident\n');
      final before = snapshot(root);
      final r = await run(['--dry-run'], 'name: mayday\ncurrent: incident\n');
      expect(r.exitCode, 0);
      expect(
          r.stdout, contains('packages/incident_sdk -> packages/mayday_sdk'));
      expect(snapshot(root).keys, before.keys);
      for (final k in before.keys) {
        expect(File(k).readAsBytesSync(), before[k], reason: k);
      }
    });

    test('conflict exits 1 with the path', () async {
      ws(root, 'packages/mayday_sdk/pubspec.yaml', 'name: theirs\n');
      final r = await run([], 'name: mayday\ncurrent: incident\n');
      expect(r.exitCode, 1);
      expect(r.stderr, contains('packages/mayday_sdk already exists'));
      expect(rs(root, 'product.yaml'), contains('current: incident'));
    });

    test('real run keeps product.yaml comment rewrites', () async {
      final r = await run(
        [],
        '# `incident run` starts it\nname: mayday\ncurrent: incident\n',
      );
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect(
        rs(root, 'product.yaml'),
        '# `mayday run` starts it\nname: mayday\ncurrent: mayday\n',
      );
    });

    test('real run renames the repository folder', () async {
      final parent = Directory.systemTemp.createTempSync('rename_root');
      final repo = Directory('${parent.path}/incident-sdk')..createSync();
      ws(repo, 'packages/incident_sdk/pubspec.yaml', 'name: incident_sdk\n');
      ws(repo, 'product.yaml', 'name: mayday\ncurrent: incident\n');
      final r = await Process.run(
        Platform.resolvedExecutable,
        ['run', script],
        workingDirectory: repo.path,
      );
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect(r.stdout, contains('Repository folder renamed.'));
      expect(repo.existsSync(), isFalse);
      final moved = Directory('${parent.path}/mayday-sdk');
      expect(
          rs(moved, 'packages/mayday_sdk/pubspec.yaml'), 'name: mayday_sdk\n');
      parent.deleteSync(recursive: true);
    });

    test('real run renames and records current', () async {
      final r = await run([], 'name: mayday\ncurrent: incident\n');
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect(rs(root, 'product.yaml'), 'name: mayday\ncurrent: mayday\n');
      expect(ex(root, 'packages/mayday_sdk/pubspec.yaml'), isTrue);
      expect(ex(root, 'packages/incident_sdk'), isFalse);
    });
  });

  test('repeat rename uses the current name for the SDK class', () async {
    final p1 = planRename(root, 'incident', 'mayday');
    await applyRename(root, p1, 'incident', 'mayday');
    final p2 = planRename(root, 'mayday', 'nidan');
    await applyRename(root, p2, 'mayday', 'nidan');
    final main = rs(root, 'lib/main.dart');
    expect(main, contains('NidanSDK.init()'));
    expect(main, isNot(contains('MaydaySDK')));
  });
}
