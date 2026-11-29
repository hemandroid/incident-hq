import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Runs `xcrun <args>`; [stdin] is written to the tool when given.
typedef Xcrun = Future<ProcessResult> Function(
  List<String> args, {
  String? stdin,
});

class DsymException implements Exception {
  DsymException(this.message);
  final String message;
  @override
  String toString() => message;
}

Future<ProcessResult> _runXcrun(List<String> args, {String? stdin}) async {
  // dwarfdump, otool, nm and swift-demangle ship with Xcode only.
  if (!Platform.isMacOS) {
    throw DsymException(
      '--dsym needs macOS with Xcode (xcrun). '
      'Run bundle-symbols on the Mac that built the app.',
    );
  }
  // An argument list, never a shell string: dSYM paths are not escaped.
  final process = await Process.start('xcrun', args);
  // Drain both pipes while writing, or a full pipe stalls the tool.
  final out = utf8.decodeStream(process.stdout);
  final err = utf8.decodeStream(process.stderr);
  if (stdin != null) process.stdin.write(stdin);
  await process.stdin.close();
  return ProcessResult(
      process.pid, await process.exitCode, await out, await err);
}

/// Turns a `.dSYM` into the `<UUID>.symmap` text files the server decodes
/// with, using Xcode's own tools.
class DsymConverter {
  DsymConverter({Xcrun? xcrun}) : _xcrun = xcrun ?? _runXcrun;

  final Xcrun _xcrun;

  /// What `--apple-source` copies: the files `L` records can point at.
  static final sourceFile = RegExp(r'\.(swift|m|mm|h|c|cc|cpp)$');

  // Only the canonical 8-4-4-4-12 form: the stripped UUID names a file path.
  static final _uuidLine = RegExp(
    r'^UUID: ([0-9A-F]{8}(?:-[0-9A-F]{4}){3}-[0-9A-F]{12}) \((\w+)\) ',
    multiLine: true,
  );
  static final _textBase = RegExp(r'segname __TEXT\s+vmaddr 0x([0-9a-f]+)');
  static final _symbol = RegExp(
    r'^([0-9a-f]{16}) [tT] (.+)$',
    multiLine: true,
  );
  static final _row = RegExp(r'^0x([0-9a-f]{16})\s+(\d+)\s+\d+\s+(\d+)\s');

  /// UUID (32 uppercase hex) to symmap text, for every architecture slice of
  /// every regular file in the bundle's DWARF folder. [sourceRoot] must be
  /// canonical: paths inside it become relative to it, others a bare name.
  Future<Map<String, String>> convert(
    String dsymPath, {
    String? sourceRoot,
  }) async {
    final dwarf = Directory(p.join(dsymPath, 'Contents', 'Resources', 'DWARF'));
    if (!dwarf.existsSync()) {
      throw DsymException(
          'No DWARF folder in $dsymPath; pass the .dSYM bundle, not its parent.');
    }
    final maps = <String, String>{};
    // followLinks: false lists a symlink as a Link, which whereType drops.
    for (final file in dwarf.listSync(followLinks: false).whereType<File>()) {
      final uuids = await _tool(['dwarfdump', '--uuid', file.path]);
      for (final m in _uuidLine.allMatches(uuids)) {
        final uuid = m[1]!.replaceAll('-', '');
        maps[uuid] = await _slice(file.path, m[2]!, uuid, sourceRoot);
      }
    }
    return maps;
  }

  Future<String> _slice(
    String file,
    String arch,
    String uuid,
    String? sourceRoot,
  ) async {
    final otool = await _tool(['otool', '-arch', arch, '-l', file]);
    final base = int.parse(
      _textBase.firstMatch(otool)?[1] ??
          (throw DsymException('otool found no __TEXT segment in $file')),
      radix: 16,
    );

    final nm = await _tool([
      'nm', '-arch', arch, '-n', '-C', '--defined-only', file, //
    ]);
    // __mh_execute_header marks the Mach-O header, not code.
    final symbols = _symbol
        .allMatches(nm)
        .where((m) => !m[2]!.startsWith('__mh_'))
        .toList();
    final demangled = (await _tool(
      ['swift-demangle', '--simplified'],
      stdin: symbols.map((m) => m[2]).join('\n'),
      file: file,
    ))
        .split('\n');
    if (demangled.length < symbols.length) {
      throw DsymException('swift-demangle failed on $file: short output');
    }

    final paths = <String, int>{};
    final lines = <(int, int, int)>[];
    var lastAddress = 0;
    var dirs = <int, String>{}, names = <int, String>{}, dirOf = <int, int>{};
    var current = 0;
    var seenLine = (0, 0);
    String pathOf(int file) {
      final name = names[file] ?? '';
      final dir = dirs[dirOf[file]];
      final full = p.normalize(
        p.isAbsolute(name) || dir == null ? name : p.join(dir, name),
      );
      return sourceRoot != null && p.isWithin(sourceRoot, full)
          ? p.relative(full, from: sourceRoot)
          : p.basename(full);
    }

    final debugLine = await _tool([
      'dwarfdump', '--debug-line', '--arch', arch, file, //
    ]);
    for (final raw in debugLine.split('\n')) {
      final line = raw.trim();
      if (line.startsWith('debug_line[')) {
        dirs = {};
        names = {};
        dirOf = {};
        seenLine = (0, 0);
      } else if (RegExp(r'^include_directories\[\s*(\d+)\] = "(.*)"$')
              .firstMatch(line)
          case final m?) {
        dirs[int.parse(m[1]!)] = m[2]!;
      } else if (RegExp(r'^file_names\[\s*(\d+)\]:').firstMatch(line)
          case final m?) {
        current = int.parse(m[1]!);
      } else if (RegExp(r'^name: "(.*)"$').firstMatch(line) case final m?) {
        names[current] = m[1]!;
      } else if (RegExp(r'^dir_index: (\d+)$').firstMatch(line) case final m?) {
        dirOf[current] = int.parse(m[1]!);
      } else if (_row.firstMatch(line) case final m?) {
        final address = int.parse(m[1]!, radix: 16) - base;
        // The empty compile unit's table holds one row at address 0.
        if (address < 0) continue;
        final ends = line.contains('end_sequence');
        var number = ends ? 0 : int.parse(m[2]!);
        var index = number == 0
            ? 0
            : paths.putIfAbsent(pathOf(int.parse(m[3]!)), () => paths.length);
        if (ends) {
          seenLine = (0, 0);
        } else if (number == 0) {
          (number, index) = seenLine;
        } else {
          seenLine = (number, index);
        }
        lines.add((address, number, index));
        if (address > lastAddress) lastAddress = address;
      }
    }
    // Rows of one address keep their table order (end of one sequence first).
    final ordered = [
      for (var i = 0; i < lines.length; i++) (lines[i], i),
    ]..sort((a, b) {
        final c = a.$1.$1.compareTo(b.$1.$1);
        return c != 0 ? c : a.$2.compareTo(b.$2);
      });

    final out = StringBuffer('incident-symmap 1\n')
      ..writeln('uuid $uuid')
      ..writeln('arch $arch')
      ..writeln('image ${p.basename(file)}');
    for (var i = 0; i < symbols.length; i++) {
      final start = int.parse(symbols[i][1]!, radix: 16) - base;
      final end = i + 1 < symbols.length
          ? int.parse(symbols[i + 1][1]!, radix: 16) - base
          : lastAddress + 1;
      if (end <= start) continue;
      var name = demangled[i];
      // Plain C symbols keep the Mach-O underscore prefix.
      if (name == symbols[i][2] && name.startsWith('_')) {
        name = name.substring(1);
      }
      out.writeln(
          'F ${start.toRadixString(16)} ${end.toRadixString(16)} $name');
    }
    for (final e in paths.entries) {
      out.writeln('S ${e.value} ${e.key}');
    }
    for (final ((address, number, index), _) in ordered) {
      out.writeln('L ${address.toRadixString(16)} $number $index');
    }
    return out.toString();
  }

  /// [args] is the tool and its arguments; a non-zero exit names the tool.
  Future<String> _tool(List<String> args, {String? stdin, String? file}) async {
    final r = await _xcrun(args, stdin: stdin);
    if (r.exitCode != 0) {
      final err = (r.stderr as String).split('\n').first;
      throw DsymException('${args.first} failed on ${file ?? args.last}: $err');
    }
    return r.stdout as String;
  }
}
