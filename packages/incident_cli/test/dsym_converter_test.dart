import 'dart:io';

import 'package:incident_cli/src/dsym_converter.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

String fixture(String name) =>
    File(p.join('test', 'fixtures', 'dsym', name)).readAsStringSync();

/// Answers each tool with its recorded output. Recorded on macOS with:
///   swiftc -g -Onone -c Fixture.swift -o Fixture.o
///   swiftc -g Fixture.o -o fixture && dsymutil fixture
///   D=fixture.dSYM/Contents/Resources/DWARF/fixture
///   xcrun dwarfdump --uuid $D            (uuid.txt)
///   xcrun otool -arch arm64 -l $D        (otool.txt)
///   xcrun nm -arch arm64 -n -C --defined-only $D   (nm.txt)
///   xcrun dwarfdump --debug-line --arch arm64 $D   (debug_line.txt)
///   names of nm.txt | xcrun swift-demangle --simplified (demangled.txt)
/// with the build directory rewritten to /build/src.
Xcrun recorded({String? uuids, String? failTool}) => (args, {stdin}) async {
      final tool = args.first;
      if (tool == failTool) return ProcessResult(1, 2, '', 'boom\nmore');
      final out = switch (tool) {
        'dwarfdump' when args[1] == '--uuid' => uuids ?? fixture('uuid.txt'),
        'dwarfdump' => fixture('debug_line.txt'),
        'otool' => fixture('otool.txt'),
        'nm' => fixture('nm.txt'),
        'swift-demangle' => fixture('demangled.txt'),
        _ => fail('unexpected tool $tool'),
      };
      return ProcessResult(1, 0, out, '');
    };

void main() {
  late Directory dsym;
  setUp(() {
    dsym = Directory.systemTemp.createTempSync('dsym_');
    final dwarf = Directory(p.join(dsym.path, 'Contents/Resources/DWARF'))
      ..createSync(recursive: true);
    File(p.join(dwarf.path, 'fixture')).createSync();
    // A symlink must not be read: it could point outside the bundle.
    Link(p.join(dwarf.path, 'link')).createSync('/etc/passwd');
  });
  tearDown(() => dsym.deleteSync(recursive: true));

  test('writes the symbol map of the recorded fixture', () async {
    final maps = await DsymConverter(xcrun: recorded()).convert(dsym.path);
    expect(maps.keys, ['64150BC699003DA38B18A5A6350A53BE']);
    expect(maps.values.single, fixture('expected.symmap'));
  });

  test('every architecture slice gets its own map', () async {
    final maps = await DsymConverter(
      xcrun: recorded(
        uuids: 'UUID: AAAAAAAA-0000-0000-0000-000000000001 (arm64) f\n'
            'UUID: BBBBBBBB-0000-0000-0000-000000000002 (x86_64) f\n',
      ),
    ).convert(dsym.path);
    expect(maps.keys, [
      'AAAAAAAA000000000000000000000001',
      'BBBBBBBB000000000000000000000002',
    ]);
    expect(maps['BBBBBBBB000000000000000000000002'], contains('arch x86_64'));
  });

  test('a malformed UUID line never becomes a map key', () async {
    final maps = await DsymConverter(
      xcrun: recorded(
        uuids: 'UUID: ------------------------------------ (arm64) f\n'
            'UUID: AAAAAAAA0000-0000-0000-000000000001- (arm64) f\n',
      ),
    ).convert(dsym.path);
    expect(maps, isEmpty);
  });

  test('paths inside sourceRoot are relative, others a bare name', () async {
    Future<String> mapFor(String? root) async => (await DsymConverter(
          xcrun: recorded(),
        ).convert(dsym.path, sourceRoot: root))
            .values
            .single;
    expect(await mapFor('/build'), contains('S 0 src/Fixture.swift\n'));
    expect(await mapFor('/elsewhere'), contains('S 0 Fixture.swift\n'));
    expect(await mapFor(null), contains('S 0 Fixture.swift\n'));
  });

  test('end of a sequence is an L record with line 0 and file 0', () async {
    final map = (await DsymConverter(xcrun: recorded()).convert(dsym.path))
        .values
        .single;
    expect(map, contains('L 7a4 0 0\n'));
  });

  test('a line-0 trap row takes the last real line of its sequence', () async {
    // Rows from the recorded table: a prologue row at line 0 with no earlier
    // line stays 0, a release trap row (line 0, file 1) after line 7 reads 7.
    final map = (await DsymConverter(xcrun: recorded()).convert(dsym.path))
        .values
        .single;
    expect(map, contains('L 590 0 0\n'));
    expect(map, contains('L 69c 7 0\n'));
    expect(map, contains('L 714 7 0\n'));
    expect(map, isNot(contains('L 69c 0 0')));
  });

  test('a failing tool is named with the first stderr line', () async {
    for (final tool in ['dwarfdump', 'otool', 'nm', 'swift-demangle']) {
      await expectLater(
        DsymConverter(xcrun: recorded(failTool: tool)).convert(dsym.path),
        throwsA(
          isA<DsymException>().having(
            (e) => e.message,
            'message',
            allOf(startsWith('$tool failed on '), endsWith(': boom')),
          ),
        ),
      );
    }
  });

  test('a bundle without a DWARF folder fails loudly', () async {
    final empty = Directory.systemTemp.createTempSync('empty_');
    addTearDown(() => empty.deleteSync(recursive: true));
    await expectLater(DsymConverter(xcrun: recorded()).convert(empty.path),
        throwsA(isA<DsymException>()));
  });

  test('real tools find both function names', () async {
    final dir = Directory.systemTemp.createTempSync('swiftc_');
    addTearDown(() => dir.deleteSync(recursive: true));
    File(p.join(dir.path, 'Fixture.swift')).writeAsStringSync(
      'func first(_ x: Int) -> Int { return x + 1 }\n'
      'func second(_ x: Int) -> Int { return first(x) * 2 }\n'
      'print(second(CommandLine.arguments.count))\n',
    );
    // dsymutil reads debug info from the object file, so keep it next to it.
    for (final args in [
      ['swiftc', '-g', '-Onone', '-c', 'Fixture.swift', '-o', 'Fixture.o'],
      ['swiftc', '-g', 'Fixture.o', '-o', 'fixture'],
      ['dsymutil', 'fixture'],
    ]) {
      final r = await Process.run(
        'xcrun',
        args,
        workingDirectory: dir.path,
      );
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }
    final root = Directory(dir.path).resolveSymbolicLinksSync();
    final maps = await DsymConverter().convert(
      p.join(root, 'fixture.dSYM'),
      sourceRoot: root,
    );
    final map = maps.values.single;
    expect(map, contains(' first(_:)\n'));
    expect(map, contains(' second(_:)\n'));
    expect(map, contains('S 0 Fixture.swift\n'));
  }, tags: 'slow', testOn: 'mac-os');
}
