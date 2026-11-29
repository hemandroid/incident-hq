import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:incident_config/incident_config.dart' show validCommitSha;
import 'package:path/path.dart' as p;

import '../dsym_converter.dart';
import '../product.dart';
import '../server_settings.dart';

/// Runs a tool; a seam so tests need no real `dump_syms`.
typedef RunProcess = Future<ProcessResult> Function(
    String executable, List<String> arguments);

/// Files one release into the server's `releases/<sha>/` folder: the
/// `.symbols` files that decode its stack traces and the release's source.
class BundleSymbolsCommand extends Command<int> {
  BundleSymbolsCommand({
    StringSink? out,
    DsymConverter? dsym,
    RunProcess? runProcess,
  })  : _out = out ?? stdout,
        _dsym = dsym ?? DsymConverter(),
        _run = runProcess ?? Process.run {
    argParser
      ..addOption('app', mandatory: true, help: 'The Flutter app folder.')
      ..addOption('symbols', help: 'The --split-debug-info folder (Flutter).')
      ..addOption('android-mapping', help: 'The R8 mapping.txt (Android).')
      ..addOption(
        'android-source',
        help: 'Folder holding java/ and kotlin/ source (Android).',
      )
      ..addMultiOption(
        'dsym',
        help: 'A .dSYM bundle (Apple). Repeat for frameworks.',
      )
      ..addOption(
        'apple-source',
        help: 'Folder of Swift and Objective-C source (Apple).',
      )
      ..addOption(
        'native',
        help: 'Folder of C/C++ binaries and .dSYM bundles (C/C++).',
      )
      ..addOption(
        'dump-syms',
        defaultsTo: 'dump_syms',
        help: 'The dump_syms executable (C/C++).',
      )
      ..addOption('sha', help: 'Commit of the build (default: git HEAD).')
      ..addFlag(
        'blame',
        negatable: false,
        help: 'Record who last changed each source line, so the server can '
            'assign tickets. Needs a git checkout.',
      )
      ..addOption('server',
          defaultsTo: '.', help: 'The server folder holding config.yaml.');
  }

  final StringSink _out;
  final DsymConverter _dsym;
  final RunProcess _run;

  @override
  final name = 'bundle-symbols';
  @override
  String get description =>
      'Copy a release\'s symbols and source into the $productName server.';

  @override
  Future<int> run() async {
    final app = argResults!['app'] as String;
    final symbolsDir = argResults!['symbols'] as String?;
    final mapping = argResults!['android-mapping'] as String?;
    final androidSource = argResults!['android-source'] as String?;
    final dsyms = argResults!['dsym'] as List<String>;
    final appleSource = argResults!['apple-source'] as String?;
    final nativeDir = argResults!['native'] as String?;
    if (symbolsDir == null &&
        mapping == null &&
        dsyms.isEmpty &&
        nativeDir == null) {
      usageException(
        'Give --symbols (Flutter), --android-mapping (Android), '
        '--dsym (Apple) or --native (C/C++).',
      );
    }
    final server = argResults!['server'] as String;

    // The sha becomes a folder name, and the SDK's COMMIT_SHA must match it.
    final given = argResults!['sha'] as String?;
    if (given != null && !validCommitSha.hasMatch(given)) {
      usageException('--sha must be 7 to 40 hex characters.');
    }
    final sha = given ?? await _gitHead(app);
    if (sha == null) {
      _out.writeln('✗ Cannot read the commit of $app. Pass --sha.');
      return 1;
    }

    final blame = argResults!['blame'] as bool;
    final top = blame ? await _gitTop(app, sha) : null;
    if (blame && top == null) {
      _out.writeln('✗ --blame needs $app inside a git checkout that has '
          'commit $sha. Fetch the commit, or drop --blame.');
      return 1;
    }

    final String releases;
    try {
      releases = p.join(
          server, loadServerSettings(server)['RELEASES_DIR'] ?? 'releases');
    } on StateError catch (e) {
      _out.writeln('✗ ${e.message}');
      return 1;
    }

    final symbols = symbolsDir == null
        ? <File>[]
        : _files(
            symbolsDir,
            recursive: false,
          ).where((f) => f.path.endsWith('.symbols')).toList();
    if (symbolsDir != null && symbols.isEmpty) {
      _out.writeln(
        '✗ No .symbols files in $symbolsDir. '
        'Build with --split-debug-info=$symbolsDir.',
      );
      return 1;
    }

    if (mapping != null && !File(mapping).existsSync()) {
      _out.writeln('✗ No mapping file at $mapping.');
      return 1;
    }

    if (androidSource != null && !Directory(androidSource).existsSync()) {
      _out.writeln('✗ No Android source folder at $androidSource.');
      return 1;
    }

    if (appleSource != null && !Directory(appleSource).existsSync()) {
      _out.writeln('✗ No Apple source folder at $appleSource.');
      return 1;
    }
    for (final d in dsyms) {
      if (!Directory(d).existsSync()) {
        _out.writeln('✗ No dSYM at $d.');
        return 1;
      }
    }
    // Convert before writing, so a failed tool leaves the release untouched.
    final symbolMaps = <String, String>{};
    try {
      for (final d in dsyms) {
        symbolMaps.addAll(
          await _dsym.convert(
            d,
            // dSYM paths are real paths, so the root must be one too.
            sourceRoot: appleSource == null
                ? null
                : Directory(appleSource).resolveSymbolicLinksSync(),
          ),
        );
      }
    } on DsymException catch (e) {
      _out.writeln('✗ ${e.message}');
      return 1;
    }

    final Map<String, String> nativeSyms;
    if (nativeDir == null) {
      nativeSyms = {};
    } else if (!Directory(nativeDir).existsSync()) {
      _out.writeln('✗ No native folder at $nativeDir.');
      return 1;
    } else {
      try {
        nativeSyms =
            await _dumpNative(nativeDir, argResults!['dump-syms'] as String);
      } on ProcessException {
        _out.writeln(
            '✗ dump_syms not found. Install it: cargo install dump_syms --locked');
        return 1;
      }
      if (nativeSyms.isEmpty) {
        _out.writeln('✗ No native binaries with symbols in $nativeDir.');
        return 1;
      }
    }

    final release = p.join(releases, sha);
    final copied = <(File, String)>[];
    if (mapping != null) _copy(File(mapping), p.join(release, 'mapping.txt'));
    final androidCount = androidSource == null
        ? 0
        : _copyTree(p.join(androidSource, 'java'), 'java', release,
                copied: copied) +
            _copyTree(p.join(androidSource, 'kotlin'), 'kotlin', release,
                copied: copied);
    for (final f in symbols) {
      _copy(f, p.join(release, p.basename(f.path)));
    }
    final sourceCount =
        _copyTree(p.join(app, 'lib'), 'lib', release, copied: copied);
    for (final e in symbolMaps.entries) {
      File(p.join(release, 'dsym', '${e.key}.symmap'))
        ..createSync(recursive: true)
        ..writeAsStringSync(e.value);
    }
    for (final e in nativeSyms.entries) {
      File(p.join(release, 'symbols', e.key))
        ..createSync(recursive: true)
        ..writeAsStringSync(e.value);
    }
    final appleCount = appleSource == null
        ? 0
        : _copyTree(
            appleSource,
            'apple',
            release,
            only: DsymConverter.sourceFile,
            skip: _isBuildOutput(appleSource),
            copied: copied,
          );
    final blamed =
        top == null ? 0 : await _writeBlame(top, sha, release, copied);

    _out
      ..writeln('✓ Copied ${symbols.length} symbols file(s), '
          '$sourceCount source file(s), '
          '${mapping == null ? 0 : 1} mapping file(s), '
          '$androidCount Android source file(s), '
          '${symbolMaps.length} Apple symbol map(s), '
          '$appleCount Apple source file(s) and '
          '${nativeSyms.length} native symbol file(s) to $release.')
      ..writeln('Build the app with --dart-define=COMMIT_SHA=$sha, '
          'then redeploy the server.');
    if (top != null) {
      _out.writeln('✓ Recorded line authors for $blamed of ${copied.length} '
          'source file(s). The server uses them to assign tickets.');
    }
    return 0;
  }

  /// The checkout's real root, or null when [app] is not in git or the
  /// checkout lacks [sha].
  Future<String?> _gitTop(String app, String sha) async {
    try {
      final r = await _run('git', ['-C', app, 'rev-parse', '--show-toplevel']);
      if (r.exitCode != 0) return null;
      final top =
          Directory((r.stdout as String).trim()).resolveSymbolicLinksSync();
      final has =
          await _run('git', ['-C', top, 'cat-file', '-e', '$sha^{commit}']);
      return has.exitCode == 0 ? top : null;
    } on ProcessException {
      return null;
    } on FileSystemException {
      return null;
    }
  }

  /// One `blame/<rel>.json` per copied file: the author email of each line
  /// at [sha], each email stored once. Files outside the checkout or not in
  /// that commit are skipped. Also copies CODEOWNERS as of [sha].
  Future<int> _writeBlame(
    String top,
    String sha,
    String release,
    List<(File, String)> copied,
  ) async {
    // The ignore list as of [sha], not the working tree, so a later edit
    // cannot change the authors recorded for an older release.
    final shown =
        await _run('git', ['-C', top, 'show', '$sha:.git-blame-ignore-revs']);
    final tmp = Directory.systemTemp.createTempSync('incident-blame-');
    final ignore = File(p.join(tmp.path, 'ignore-revs'));
    if (shown.exitCode == 0) ignore.writeAsStringSync(shown.stdout as String);
    try {
      return await _blameFiles(top, sha, release, copied, ignore);
    } finally {
      tmp.deleteSync(recursive: true);
    }
  }

  Future<int> _blameFiles(
    String top,
    String sha,
    String release,
    List<(File, String)> copied,
    File ignore,
  ) async {
    var written = 0;
    for (final (file, rel) in copied) {
      final repoPath = p.relative(file.resolveSymbolicLinksSync(), from: top);
      if (p.split(repoPath).first == '..') continue;
      final r = await _run('git', [
        '-C', top, 'blame', '--line-porcelain', //
        if (ignore.existsSync()) ...['--ignore-revs-file', ignore.path],
        sha, '--', repoPath,
      ]);
      if (r.exitCode != 0) continue;
      final index = <String, int>{};
      // Content lines start with a tab, so source text never reads as a
      // header.
      final lines = [
        for (final line in (r.stdout as String).split('\n'))
          if (line.startsWith('author-mail '))
            index.putIfAbsent(
              line
                  .substring(12)
                  .replaceAll(RegExp('[<>]'), '')
                  .trim()
                  .toLowerCase(),
              () => index.length,
            ),
      ];
      File(p.join(release, 'blame', '$rel.json'))
        ..createSync(recursive: true)
        ..writeAsStringSync(jsonEncode({
          'path': p.posix.joinAll(p.split(repoPath)),
          'emails': index.keys.toList(),
          'lines': lines,
        }));
      written++;
    }
    for (final path in [
      '.github/CODEOWNERS',
      'CODEOWNERS',
      'docs/CODEOWNERS'
    ]) {
      final r = await _run('git', ['-C', top, 'show', '$sha:$path']);
      if (r.exitCode != 0) continue;
      File(p.join(release, 'CODEOWNERS'))
        ..createSync(recursive: true)
        ..writeAsStringSync(r.stdout as String);
      break;
    }
    return written;
  }

  static final _module = RegExp(r'^MODULE \S+ \S+ ([0-9A-Fa-f]{1,64}) (.+)$');
  // ELF, Mach-O 64 and fat Mach-O (whose magic is also Java's .class, so
  // .class files are excluded by name before this check).
  static const _magics = [
    [0x7f, 0x45, 0x4c, 0x46],
    [0xcf, 0xfa, 0xed, 0xfe],
    [0xca, 0xfe, 0xba, 0xbe],
  ];

  /// Runs dump_syms on every binary under [dir]. Returns `<name>/<id>/<name>.sym`
  /// -> text. The path comes from the tool's MODULE line, which is untrusted
  /// input, so it is validated before it names a file. A binary and its dSYM
  /// share an id: the dSYM holds the line records and the binary the unwind
  /// records, so they are dumped together in one run. Should that run fail,
  /// or should the copies sharing an id include no dSYM (one library found
  /// in several build folders), the larger single output wins.
  Future<Map<String, String>> _dumpNative(String dir, String dumpSyms) async {
    final out = <String, String>{};
    final sources = <String, List<String>>{};
    for (final f in _files(dir, recursive: true)) {
      if (f.path.endsWith('.o') || f.path.endsWith('.class')) continue;
      // CMake's compiler-probe binaries live here and are not the app's.
      if (p.split(p.relative(f.path, from: dir)).contains('CMakeFiles')) {
        continue;
      }
      final bool binary;
      try {
        binary = _isBinary(f);
      } on FileSystemException {
        _out.writeln('! Skipped ${f.path}: unreadable');
        continue;
      }
      if (!binary) continue;
      final r = await _run(dumpSyms, [f.path]);
      if (r.exitCode != 0) {
        _out.writeln('! Skipped ${f.path}: dump_syms exit ${r.exitCode}');
        continue;
      }
      final text = r.stdout as String;
      final m = _module.firstMatch(text.split('\n').first.trimRight());
      final name = m?.group(2);
      if (name == null ||
          name == '.' ||
          name == '..' ||
          name.contains(RegExp(r'[/\\\x00]'))) {
        _out.writeln('! Skipped ${f.path}: no usable MODULE line');
        continue;
      }
      final stem =
          name.endsWith('.pdb') ? name.substring(0, name.length - 4) : name;
      final key = p.join(name, m!.group(1)!, '$stem.sym');
      final paths = (sources[key] ??= [])..add(f.path);
      if (paths.length > 1 &&
          paths.any((x) => x.contains('.dSYM${p.separator}'))) {
        final merged = await _run(dumpSyms, paths);
        final mergedText = merged.stdout as String;
        if (merged.exitCode == 0 &&
            mergedText.split('\n').first.trimRight() ==
                text.split('\n').first.trimRight()) {
          out[key] = mergedText;
          continue;
        }
      }
      if ((out[key]?.length ?? -1) < text.length) out[key] = text;
    }
    return out;
  }

  static bool _isBinary(File f) {
    final raf = f.openSync();
    try {
      final head = raf.readSync(4);
      return _magics.any((m) => head.length == 4 && _same(head, m));
    } finally {
      raf.closeSync();
    }
  }

  static bool _same(List<int> a, List<int> b) {
    for (var i = 0; i < b.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Regular files only: a symlink inside lib/ could otherwise pull in a file
  /// from outside the app.
  static List<File> _files(String dir, {required bool recursive}) {
    final d = Directory(dir);
    if (!d.existsSync()) return [];
    return d
        .listSync(recursive: recursive, followLinks: false)
        .whereType<File>()
        .toList();
  }

  // Build output and dependency checkouts hold vendored crash reporters
  // (PLCrashReporter, Crashpad) that no stack frame of the app points at.
  static const _buildFolders = {
    'build',
    'DerivedData',
    '.build',
    'SourcePackages',
    'Pods',
    'dd',
  };

  /// Returns a test for a file's path segments under [root]: true when a
  /// folder above the file is a known build folder, an app bundle (a `.app`
  /// holding Info.plist) or a build output folder holding one. Folder results
  /// are cached, as every file re-checks its ancestors.
  static bool Function(List<String> parts) _isBuildOutput(String root) {
    final cache = <String, bool>{};
    bool isBundle(String dir) =>
        dir.endsWith('.app') && File(p.join(dir, 'Info.plist')).existsSync();
    bool skipDir(String dir) => cache.putIfAbsent(
          dir,
          () =>
              _buildFolders.contains(p.basename(dir)) ||
              isBundle(dir) ||
              Directory(dir)
                  .listSync(followLinks: false)
                  .any((e) => e is Directory && isBundle(e.path)),
        );
    return (parts) {
      for (var i = 1; i < parts.length; i++) {
        if (skipDir(p.joinAll([root, ...parts.take(i)]))) return true;
      }
      return false;
    };
  }

  /// Copies every file under [from] to `<release>/source/<prefix>/`, keeping
  /// its relative path; [only] limits it to matching paths. Returns how many
  /// files it copied.
  static int _copyTree(
    String from,
    String prefix,
    String release, {
    RegExp? only,
    bool Function(List<String> parts)? skip,
    List<(File, String)>? copied,
  }) {
    final files = _files(from, recursive: true)
        .where((f) =>
            (only == null || only.hasMatch(f.path)) &&
            (skip == null || !skip(p.split(p.relative(f.path, from: from)))))
        .toList();
    for (final f in files) {
      final rel = p.join(prefix, p.relative(f.path, from: from));
      _copy(f, p.join(release, 'source', rel));
      copied?.add((f, p.posix.joinAll(p.split(rel))));
    }
    return files.length;
  }

  static void _copy(File from, String to) {
    Directory(p.dirname(to)).createSync(recursive: true);
    from.copySync(to);
  }

  /// Null when [app] is not a git checkout or git is missing.
  static Future<String?> _gitHead(String app) async {
    try {
      final r = await Process.run('git', ['-C', app, 'rev-parse', 'HEAD']);
      final sha = (r.stdout as String).trim();
      return r.exitCode == 0 && RegExp(r'^[0-9a-f]{40}$').hasMatch(sha)
          ? sha
          : null;
    } on ProcessException {
      return null;
    }
  }
}
