import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:incident_cli/src/commands/bundle_symbols_command.dart';
import 'package:incident_cli/src/dsym_converter.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory root;
  late String app, symbols, server;

  setUp(() {
    root = Directory.systemTemp.createTempSync('bundle_');
    app = p.join(root.path, 'app');
    symbols = p.join(root.path, 'symbols');
    server = p.join(root.path, 'server');
    for (final f in ['lib/main.dart', 'lib/src/cart.dart']) {
      File(p.join(app, f))
        ..createSync(recursive: true)
        ..writeAsStringSync('// $f');
    }
    File(
      p.join(symbols, 'app.android-arm64.symbols'),
    ).createSync(recursive: true);
    File(p.join(symbols, 'notes.txt')).createSync();
    Directory(server).createSync();
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<(int?, String)> run(
    List<String> args, {
    bool withSymbols = true,
    DsymConverter? dsym,
    RunProcess? runProcess,
  }) async {
    final out = StringBuffer();
    final runner = CommandRunner<int>('incident', 'test')
      ..addCommand(
          BundleSymbolsCommand(out: out, dsym: dsym, runProcess: runProcess));
    final code = await runner.run([
      'bundle-symbols',
      '--app', app, '--server', server, //
      if (withSymbols) ...['--symbols', symbols],
      ...args,
    ]);
    return (code, out.toString());
  }

  test('copies symbols and every source file to the release folder', () async {
    final (code, out) = await run(['--sha', 'abc1234']);
    final release = p.join(server, 'releases', 'abc1234');
    expect(code, 0);
    expect(
      File(p.join(release, 'app.android-arm64.symbols')).existsSync(),
      isTrue,
    );
    expect(File(p.join(release, 'notes.txt')).existsSync(), isFalse);
    expect(
      File(p.join(release, 'source/lib/main.dart')).readAsStringSync(),
      '// lib/main.dart',
    );
    expect(
      File(p.join(release, 'source/lib/src/cart.dart')).existsSync(),
      isTrue,
    );
    expect(out, contains('1 symbols file(s), 2 source file(s)'));
    expect(out, contains('--dart-define=COMMIT_SHA=abc1234'));
  });

  test('RELEASES_DIR in config.yaml moves the destination', () async {
    File(
      p.join(server, 'config.yaml'),
    ).writeAsStringSync('RELEASES_DIR: out\n');
    final (code, _) = await run(['--sha', 'abc1234']);
    expect(code, 0);
    expect(
      File(
        p.join(server, 'out/abc1234/app.android-arm64.symbols'),
      ).existsSync(),
      isTrue,
    );
  });

  test('no .symbols files exits 1 naming the flag to build with', () async {
    File(p.join(symbols, 'app.android-arm64.symbols')).deleteSync();
    final (code, out) = await run(['--sha', 'abc1234']);
    expect(code, 1);
    expect(
      out,
      contains(
        'No .symbols files in $symbols. '
        'Build with --split-debug-info=$symbols.',
      ),
    );
    expect(Directory(p.join(server, 'releases')).existsSync(), isFalse);
  });

  test('a sha that is not hex is a usage error and writes nothing', () async {
    await expectLater(run(['--sha', '../x']), throwsA(isA<UsageException>()));
    expect(Directory(p.join(server, 'releases')).existsSync(), isFalse);
  });

  test('without --sha and outside a git checkout it exits 1', () async {
    final (code, out) = await run([]);
    expect(code, 1);
    expect(out, contains('Pass --sha'));
  });

  group('Android', () {
    late String mapping, androidSrc;
    setUp(() {
      mapping = p.join(root.path, 'mapping.txt');
      File(mapping).writeAsStringSync('a.B -> c.D:\n');
      androidSrc = p.join(root.path, 'src');
      for (final f in [
        'kotlin/dev/incident/demo/CartScreen.kt',
        'java/dev/incident/demo/Legacy.java',
        'res/ignored.xml',
      ]) {
        File(p.join(androidSrc, f))
          ..createSync(recursive: true)
          ..writeAsStringSync('// $f');
      }
    });

    test('mapping and java/kotlin sources land at the exact paths', () async {
      final (code, out) = await run([
        '--sha', 'abc1234', '--android-mapping', mapping, //
        '--android-source', androidSrc,
      ]);
      final release = p.join(server, 'releases', 'abc1234');
      expect(code, 0);
      expect(
        File(p.join(release, 'mapping.txt')).readAsStringSync(),
        'a.B -> c.D:\n',
      );
      expect(
        File(
          p.join(release, 'source/kotlin/dev/incident/demo/CartScreen.kt'),
        ).existsSync(),
        isTrue,
      );
      expect(
        File(
          p.join(release, 'source/java/dev/incident/demo/Legacy.java'),
        ).existsSync(),
        isTrue,
      );
      expect(Directory(p.join(release, 'source/res')).existsSync(), isFalse);
      expect(
        out,
        contains(
          '1 mapping file(s), 2 Android source file(s), '
          '0 Apple symbol map(s), 0 Apple source file(s) and 0 native',
        ),
      );
    });

    test('--android-mapping alone is valid', () async {
      final (code, _) = await run([
        '--sha',
        'abc1234',
        '--android-mapping',
        mapping,
      ], withSymbols: false);
      expect(code, 0);
      expect(
        File(p.join(server, 'releases/abc1234/mapping.txt')).existsSync(),
        isTrue,
      );
    });

    test('a missing mapping file exits 1 and writes nothing', () async {
      final (code, out) = await run([
        '--sha',
        'abc1234',
        '--android-mapping',
        '$mapping.nope',
      ]);
      expect(code, 1);
      expect(out, contains('No mapping file'));
      expect(Directory(p.join(server, 'releases')).existsSync(), isFalse);
    });

    test('a missing --android-source folder exits 1 and writes nothing',
        () async {
      final (code, out) = await run([
        '--sha',
        'abc1234',
        '--android-mapping',
        mapping,
        '--android-source',
        '$androidSrc.nope',
      ]);
      expect(code, 1);
      expect(out, contains('No Android source folder at $androidSrc.nope.'));
      expect(Directory(p.join(server, 'releases')).existsSync(), isFalse);
    });

    test('neither --symbols, --android-mapping nor --dsym is a usage error',
        () async {
      await expectLater(
        run(['--sha', 'abc1234'], withSymbols: false),
        throwsA(
          isA<UsageException>().having(
            (e) => e.message,
            'message',
            'Give --symbols (Flutter), --android-mapping (Android), '
                '--dsym (Apple) or --native (C/C++).',
          ),
        ),
      );
    });
  });

  group('Apple', () {
    late String dsym, appleSrc;
    final seen = <(String, String?)>[];
    late DsymConverter converter;
    setUp(() {
      seen.clear();
      dsym = p.join(root.path, 'App.app.dSYM');
      Directory(dsym).createSync();
      appleSrc = p.join(root.path, 'ios');
      for (final f in [
        'App/Cart.swift',
        'App/Legacy.m',
        'App/Legacy.h',
        'App/Cart.cpp',
        'App/notes.txt',
        'App/Info.plist',
        'Pods/PLCrashReporter/Crash.m',
        'build/Gen.swift',
        'DerivedData/X/Y.swift',
        '.build/checkouts/Z.swift',
        'SourcePackages/checkouts/Crashpad/c.cc',
        'dd/Build/W.swift',
        'App.app/Info.plist',
        'App.app/Resources/V.swift',
        'out/Runner.app/Info.plist',
        'out/Vendor/Crash.m',
        'Notes.app/N.swift',
      ]) {
        File(p.join(appleSrc, f))
          ..createSync(recursive: true)
          ..writeAsStringSync('// $f');
      }
      converter = _FakeConverter(seen);
    });

    test('--dsym alone writes one symbol map per UUID', () async {
      final (code, out) = await run(
        ['--sha', 'abc1234', '--dsym', dsym],
        withSymbols: false,
        dsym: converter,
      );
      final release = p.join(server, 'releases', 'abc1234');
      expect(code, 0);
      expect(
        File(p.join(release, 'dsym', '${_FakeConverter.uuid}.symmap'))
            .readAsStringSync(),
        'incident-symmap 1\n',
      );
      expect(seen, [(dsym, null)]);
      expect(
        out,
        contains(
          '0 mapping file(s), 0 Android source file(s), '
          '1 Apple symbol map(s), 0 Apple source file(s) and 0 native',
        ),
      );
    });

    test('--apple-source copies only source extensions, root is canonical',
        () async {
      final (code, out) = await run(
        ['--sha', 'abc1234', '--dsym', dsym, '--apple-source', appleSrc],
        withSymbols: false,
        dsym: converter,
      );
      final copied = p.join(server, 'releases/abc1234/source/apple/App');
      expect(code, 0);
      expect(
        Directory(copied).listSync().map((e) => p.basename(e.path)).toList()
          ..sort(),
        ['Cart.cpp', 'Cart.swift', 'Legacy.h', 'Legacy.m'],
      );
      // Build folders and app bundles are skipped; Notes.app has no
      // Info.plist, so it is a plain source folder.
      expect(
        Directory(p.join(server, 'releases/abc1234/source/apple'))
            .listSync()
            .map((e) => p.basename(e.path))
            .toList()
          ..sort(),
        ['App', 'Notes.app'],
      );
      expect(seen.single.$2, Directory(appleSrc).resolveSymbolicLinksSync());
      expect(out, contains('5 Apple source file(s) and 0 native'));
    });

    test('a missing .dSYM exits 1 and writes nothing', () async {
      final (code, out) = await run(
        ['--sha', 'abc1234', '--dsym', '$dsym.nope'],
        withSymbols: false,
        dsym: converter,
      );
      expect(code, 1);
      expect(out, contains('✗ No dSYM at $dsym.nope.'));
      expect(Directory(p.join(server, 'releases')).existsSync(), isFalse);
    });

    test('a missing --apple-source folder exits 1 and writes nothing',
        () async {
      final (code, out) = await run(
        ['--sha', 'abc1234', '--dsym', dsym, '--apple-source', '$appleSrc.no'],
        withSymbols: false,
        dsym: converter,
      );
      expect(code, 1);
      expect(out, contains('✗ No Apple source folder at $appleSrc.no.'));
      expect(Directory(p.join(server, 'releases')).existsSync(), isFalse);
    });

    test('a DsymException exits 1 with its message and writes nothing',
        () async {
      File(p.join(dsym, 'Contents/Resources/DWARF/App'))
          .createSync(recursive: true);
      final (code, out) = await run(
        ['--sha', 'abc1234', '--dsym', dsym],
        withSymbols: false,
        dsym: DsymConverter(
          xcrun: (args, {stdin}) async =>
              throw DsymException('--dsym needs macOS with Xcode (xcrun).'),
        ),
      );
      expect(code, 1);
      expect(out, contains('✗ --dsym needs macOS with Xcode (xcrun).'));
      expect(Directory(p.join(server, 'releases')).existsSync(), isFalse);
    });
  });

  group('native', () {
    late String nativeDir;
    final elf = [0x7f, 0x45, 0x4c, 0x46, 1, 2];
    final macho = [0xcf, 0xfa, 0xed, 0xfe, 3, 4];
    final calls = <String>[];

    void put(String rel, List<int> bytes) => File(p.join(nativeDir, rel))
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes);

    /// The fake prints one MODULE line per file, chosen by file name.
    RunProcess tool(Map<String, String> byBase, {int exit = 0}) =>
        (exe, args) async {
          calls.add('$exe ${p.basename(args.single)}');
          return ProcessResult(
              0, exit, byBase[p.basename(args.single)] ?? '', '');
        };

    String sym(String id, String name, [String body = '']) =>
        'MODULE Linux arm64 $id $name\n$body';

    Future<(int?, String)> native(RunProcess r,
            [List<String> more = const []]) =>
        run(['--sha', 'abc1234', '--native', nativeDir, ...more],
            withSymbols: false, runProcess: r);

    File symFile(String rel) =>
        File(p.join(server, 'releases/abc1234/symbols', rel));

    setUp(() {
      calls.clear();
      nativeDir = p.join(root.path, 'native');
      Directory(nativeDir).createSync();
    });

    test('ELF and Mach-O land at <name>/<id>/<name>.sym, others are skipped',
        () async {
      put('libapp.so', elf);
      put('demo', macho);
      put('demo.o', macho);
      put('Foo.class', [0xca, 0xfe, 0xba, 0xbe]);
      put('Bar.class', elf);
      put('notes.txt', [0x68, 0x69, 0x21, 0x21]);
      put('tiny', [1]);
      final (code, out) = await native(
          tool({
            'libapp.so': sym('AB12', 'libapp.so', 'a'),
            'demo': sym('CD34', 'demo', 'b'),
          }),
          ['--dump-syms', 'fake-dump']);
      expect(code, 0);
      expect(symFile('libapp.so/AB12/libapp.so.sym').readAsStringSync(),
          sym('AB12', 'libapp.so', 'a'));
      expect(symFile('demo/CD34/demo.sym').existsSync(), isTrue);
      expect(calls..sort(), ['fake-dump demo', 'fake-dump libapp.so']);
      expect(
        out,
        contains('0 Android source file(s), 0 Apple symbol map(s), '
            '0 Apple source file(s) and 2 native symbol file(s) to '),
      );
    });

    test('CMake compiler-probe binaries under CMakeFiles are not dumped',
        () async {
      put('build/libapp.so', elf);
      put('build/CMakeFiles/3.28/CompilerIdC/CMakeDetermineCompilerABI_C.bin',
          elf);
      put('build/CMakeFiles/3.28/CompilerIdC/a.out', macho);
      final (code, _) = await native(
          tool({'libapp.so': sym('AB12', 'libapp.so')}),
          ['--dump-syms', 'fake-dump']);
      expect(code, 0);
      expect(calls, ['fake-dump libapp.so']);
    });

    test('a hostile MODULE name is skipped and nothing escapes the release',
        () async {
      put('a', elf);
      put('b', elf);
      put('c', elf);
      put('ok', elf);
      final (code, out) = await native(tool({
        'a': sym('AB12', '../evil'),
        'b': sym('AB12', 'x\\y'),
        'c': sym('ZZ', 'c'),
        'ok': sym('AB12', 'ok'),
      }));
      expect(code, 0);
      expect('no usable MODULE line'.allMatches(out).length, 3);
      expect(
          File(p.join(server, 'releases/abc1234/evil')).existsSync(), isFalse);
      expect(symFile('ok/AB12/ok.sym').existsSync(), isTrue);
    });

    // The dSYM's output is smaller than the binary's (no unwind records), so
    // picking one by size dropped every file:line.
    test('a binary and its dSYM with one id are dumped together', () async {
      put('demo', macho);
      put('demo.dSYM/Contents/Resources/DWARF/demo', macho);
      final merged = sym('CD34', 'demo', 'FUNC lines\nSTACK CFI');
      final (code, _) = await native((exe, args) async => ProcessResult(
          0,
          0,
          args.length == 2
              ? merged
              : args.single.contains('dSYM')
                  ? sym('CD34', 'demo', 'FUNC lines')
                  : sym('CD34', 'demo', 'STACK CFI and more'),
          ''));
      expect(code, 0);
      expect(symFile('demo/CD34/demo.sym').readAsStringSync(), merged);
    });

    test('a failed joint dump keeps the larger single output', () async {
      put('demo', macho);
      put('demo.dSYM/Contents/Resources/DWARF/demo', macho);
      final big = sym('CD34', 'demo', 'STACK CFI and more');
      final (code, _) = await native((exe, args) async => args.length == 2
          ? ProcessResult(0, 1, '', 'boom')
          : ProcessResult(0, 0,
              args.single.contains('dSYM') ? sym('CD34', 'demo') : big, ''));
      expect(code, 0);
      expect(symFile('demo/CD34/demo.sym').readAsStringSync(), big);
    });

    test('copies of one library without a dSYM are not dumped jointly',
        () async {
      put('a/libapp.so', elf);
      put('b/libapp.so', elf);
      put('c/libapp.so', elf);
      final big = sym('EF56', 'libapp.so', 'STACK CFI and more');
      var joint = 0;
      final (code, _) = await native((exe, args) async {
        if (args.length > 1) joint++;
        return ProcessResult(
            0,
            0,
            args.single.contains('${p.separator}b${p.separator}')
                ? big
                : sym('EF56', 'libapp.so'),
            '');
      });
      expect(code, 0);
      expect(joint, 0);
      expect(symFile('libapp.so/EF56/libapp.so.sym').readAsStringSync(), big);
    });

    test('a .pdb suffix is dropped from the file stem only', () async {
      put('app.exe', elf);
      await native(tool({'app.exe': sym('AB12', 'app.pdb')}));
      expect(symFile('app.pdb/AB12/app.sym').existsSync(), isTrue);
    });

    test('a failing dump_syms is skipped; nothing usable exits 1', () async {
      put('demo', elf);
      final (code, out) = await native(tool({}, exit: 2));
      expect(code, 1);
      expect(
          out,
          contains('! Skipped ${p.join(nativeDir, 'demo')}: '
              'dump_syms exit 2'));
      expect(out, contains('✗ No native binaries with symbols in $nativeDir.'));
      expect(Directory(p.join(server, 'releases')).existsSync(), isFalse);
    });

    test('an unreadable candidate is skipped, the rest still bundle', () async {
      put('locked', elf);
      put('ok', elf);
      final locked = p.join(nativeDir, 'locked');
      expect(Process.runSync('chmod', ['000', locked]).exitCode, 0);
      addTearDown(() => Process.runSync('chmod', ['644', locked]));
      final (code, out) = await native(tool({'ok': sym('AB12', 'ok')}));
      expect(code, 0);
      expect(out, contains('! Skipped $locked: unreadable'));
      expect(symFile('ok/AB12/ok.sym').existsSync(), isTrue);
    }, testOn: 'posix');

    test('a missing dump_syms exits 1 with the install command', () async {
      put('demo', elf);
      final (code, out) = await native(
          (_, __) async => throw const ProcessException('dump_syms', []));
      expect(code, 1);
      expect(
          out,
          contains('✗ dump_syms not found. Install it: '
              'cargo install dump_syms --locked'));
      expect(Directory(p.join(server, 'releases')).existsSync(), isFalse);
    });

    test('a missing --native folder exits 1', () async {
      final (code, out) = await run(
          ['--sha', 'abc1234', '--native', '$nativeDir.nope'],
          withSymbols: false, runProcess: tool({}));
      expect(code, 1);
      expect(out, contains('✗ No native folder at $nativeDir.nope.'));
    });
  });
  group('--blame', () {
    Future<String> git(List<String> args,
        {String email = 'ana@acme.com'}) async {
      final r = await Process.run('git', [
        '-C', app, '-c', 'user.name=Dev', '-c', 'user.email=$email', //
        '-c', 'commit.gpgsign=false', ...args,
      ]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      return (r.stdout as String).trim();
    }

    Map<String, dynamic> blameOf(String sha, String rel) => jsonDecode(
          File(p.join(server, 'releases', sha, 'blame', '$rel.json'))
              .readAsStringSync(),
        ) as Map<String, dynamic>;

    setUp(() async {
      File(p.join(app, 'lib/main.dart')).writeAsStringSync('a\nb\n');
      await git(['init', '-q']);
      await git(['add', '.']);
      await git(['commit', '-qm', 'one'], email: 'Ana@Acme.com');
      File(p.join(app, 'lib/main.dart')).writeAsStringSync('a\nb\nc\n');
      await git(['commit', '-qam', 'two'], email: 'bo@acme.com');
    });

    test('writes the author of each line at the release commit', () async {
      final sha = await git(['rev-parse', 'HEAD']);
      // A later uncommitted edit must not shift the release's lines.
      File(p.join(app, 'lib/main.dart')).writeAsStringSync('x\na\nb\nc\n');
      final (code, out) = await run(['--blame', '--sha', sha]);
      expect(code, 0);
      final blame = blameOf(sha, 'lib/main.dart');
      expect(blame['path'], 'lib/main.dart');
      expect(blame['emails'], ['ana@acme.com', 'bo@acme.com']);
      expect(blame['lines'], [0, 0, 1]);
      expect(out, contains('The server uses them to assign tickets.'));
    });

    test('skips commits listed in .git-blame-ignore-revs at the release',
        () async {
      File(p.join(app, 'lib/main.dart')).writeAsStringSync('a \nb\nc\n');
      await git(['commit', '-qam', 'format'], email: 'bot@acme.com');
      final format = await git(['rev-parse', 'HEAD']);
      File(p.join(app, '.git-blame-ignore-revs'))
          .writeAsStringSync('$format\n');
      await git(['add', '.']);
      await git(['commit', '-qm', 'ignore format']);
      final sha = await git(['rev-parse', 'HEAD']);
      final (code, _) = await run(['--blame', '--sha', sha]);
      expect(code, 0);
      expect(blameOf(sha, 'lib/main.dart')['emails'],
          isNot(contains('bot@acme.com')));
    });

    test('ignores a .git-blame-ignore-revs not in the release commit',
        () async {
      File(p.join(app, 'lib/main.dart')).writeAsStringSync('a \nb\nc\n');
      await git(['commit', '-qam', 'format'], email: 'bot@acme.com');
      final format = await git(['rev-parse', 'HEAD']);
      File(p.join(app, '.git-blame-ignore-revs'))
          .writeAsStringSync('$format\n');
      final (code, _) = await run(['--blame', '--sha', format]);
      expect(code, 0);
      expect(
          blameOf(format, 'lib/main.dart')['emails'], contains('bot@acme.com'));
    });

    test('copies CODEOWNERS from .github at the release commit', () async {
      File(p.join(app, '.github/CODEOWNERS'))
        ..createSync(recursive: true)
        ..writeAsStringSync('/lib/ @acme/payments\n');
      await git(['add', '.']);
      await git(['commit', '-qm', 'owners']);
      final sha = await git(['rev-parse', 'HEAD']);
      await run(['--blame', '--sha', sha]);
      expect(
        File(p.join(server, 'releases', sha, 'CODEOWNERS')).readAsStringSync(),
        '/lib/ @acme/payments\n',
      );
    });

    test('a commit missing from the checkout exits 1 before writing', () async {
      final (code, out) = await run(['--blame', '--sha', 'abc1234']);
      expect(code, 1);
      expect(out, contains('--blame needs'));
      expect(Directory(p.join(server, 'releases')).existsSync(), isFalse);
    });

    test('without --blame no blame folder is written', () async {
      final sha = await git(['rev-parse', 'HEAD']);
      await run(['--sha', sha]);
      expect(
        Directory(p.join(server, 'releases', sha, 'blame')).existsSync(),
        isFalse,
      );
    });
  });
}

/// Records what the command asked for and returns one tiny map.
class _FakeConverter implements DsymConverter {
  _FakeConverter(this.seen);
  static const uuid = '64150BC699003DA38B18A5A6350A53BE';
  final List<(String, String?)> seen;

  @override
  Future<Map<String, String>> convert(
    String dsymPath, {
    String? sourceRoot,
  }) async {
    seen.add((dsymPath, sourceRoot));
    return {uuid: 'incident-symmap 1\n'};
  }
}
