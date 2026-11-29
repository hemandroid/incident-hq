import 'dart:convert';
import 'dart:io';

/// What a rename would do. Paths are relative to the root, with `/`.
class RenamePlan {
  /// Files whose content changes (paths before the move).
  final List<String> changedFiles;

  /// Topmost moved directory (or the file itself) -> its new path.
  final Map<String, String> movedPaths;

  /// Every moved file -> its new path. Needed because a moved directory may
  /// hold files whose content does not change.
  final Map<String, String> fileMoves;

  RenamePlan(this.changedFiles, this.movedPaths, this.fileMoves);

  bool get isEmpty =>
      changedFiles.isEmpty && movedPaths.isEmpty && fileMoves.isEmpty;
}

// Files never scanned for content: binaries. Every other file is read as
// UTF-8 and skipped if it does not decode.
const _binaryExtensions = {
  '.png', '.jpg', '.jpeg', '.gif', '.webp', '.ico', '.icns', '.jar', '.zip', //
  '.gz', '.tgz', '.pdf', '.mp4', '.mov', '.ttf', '.otf', '.woff', '.woff2',
  '.keystore', '.jks', '.so', '.a', '.dylib', '.o', '.class', '.dmg',
};
const _skipDirs = {
  '.git', '.dart_tool', 'build', 'node_modules', '.idea', 'Pods', '.gradle', //
  '.superpowers', '.worktrees',
};

// The rename tool and its fixtures; everything else under tool/ (the export
// manifest, the engine build script) names the product and is rewritten.
const _selfFiles = {
  'tool/rename.dart',
  'tool/rename_lib.dart',
  'tool/test/rename_test.dart',
};

// flutter_export_environment.sh and local.properties are generated and hold
// absolute machine paths. Example files (`.env.example`,
// `dart_defines.example.json`) are templates, not secrets, so their keys
// follow the code. Local files (`*.local.*`) are never read or written.
bool _isSecret(String name) =>
    name == 'flutter_export_environment.sh' ||
    name == 'local.properties' ||
    !_isTemplate(name) &&
        (name == '.env' ||
            name.startsWith('.env.') ||
            name.startsWith('dart_defines') && name.endsWith('.json') ||
            name.contains('.local.')) ||
    name.endsWith('.lock');

bool _isTemplate(String name) =>
    name.endsWith('.example') || name == 'dart_defines.example.json';

/// The value of the top-level `key:` line in product.yaml [text], or null.
String? productField(String text, String key) =>
    RegExp('^$key:\\s*(\\S+)', multiLine: true).firstMatch(text)?.group(1);

String pascalCase(String s) => s
    .split('_')
    .where((p) => p.isNotEmpty)
    .map((p) => p[0].toUpperCase() + p.substring(1))
    .join();

String _camelCase(String s) {
  final p = pascalCase(s);
  return p[0].toLowerCase() + p.substring(1);
}

/// Every spelling of [o] in [s] becomes the same spelling of [n]: `incident`,
/// `Incident`, `INCIDENT`, also inside longer names (`IncidentQueue`,
/// `sampleIncident`, `incident_queue.dart`, `INCIDENT_ENDPOINT`). The English
/// words `incidental` and `coincident` are not the product and stay.
String renameText(String s, String o, String n) {
  final up = RegExp.escape(o.toUpperCase());
  final pascal = RegExp.escape(pascalCase(o));
  final lower = RegExp.escape(o);
  return s
      .replaceAll(RegExp('(?<!CO)$up(?!AL)'), n.toUpperCase())
      .replaceAll(RegExp('$pascal(?!al)'), pascalCase(n))
      .replaceAllMapped(
        RegExp('(?<![Cc]o)$lower(?!al)(?=([A-Z])?)'),
        // `incidentJson` -> `raftixJson`; a multi-word name stays camelCase.
        (m) => m[1] == null ? n : _camelCase(n),
      );
}

// Markdown prose keeps the plain word ("an incident was filed"). Names in
// prose (`IncidentQueue`, `incident_sdk`, `dev.incident`, paths) and
// everything inside code spans and fenced blocks are renamed.
String _renameMarkdown(String s, String o, String n) {
  final plain = RegExp(
    '^(?:${RegExp.escape(o)}|${RegExp.escape(pascalCase(o))}|'
    '${RegExp.escape(o.toUpperCase())})[sS]?\$',
  );
  return s.replaceAllMapped(
    RegExp(r'```[\s\S]*?```|`[^`\n]*`|[A-Za-z0-9_./\\-]+'),
    (m) {
      final t = m[0]!;
      if (t.startsWith('`')) return renameText(t, o, n);
      final core = t.replaceAll(RegExp(r'^[-./\\]+|[-./\\]+$'), '');
      return plain.hasMatch(core) ? t : renameText(t, o, n);
    },
  );
}

String _rewrite(String text, String relPath, String o, String n) {
  if (!relPath.endsWith('.md')) return renameText(text, o, n);
  // Commands in prose: "run incident check".
  final t = text.replaceAll(
    RegExp(
      '(?<=^|[\\s(])${RegExp.escape(o)}'
      '(?= (?:create|check|bundle-symbols|test-crash|engine|run)\\b)',
      multiLine: true,
    ),
    n,
  );
  return _renameMarkdown(t, o, n);
}

/// New path for [rel], or [rel] itself when nothing moves.
String _movePath(String rel, String o, String n) =>
    rel.split('/').map((seg) => renameText(seg, o, n)).join('/');

Iterable<File> _walk(Directory dir) sync* {
  for (final e in dir.listSync(followLinks: false)) {
    final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
    if (e is Directory) {
      if (_skipDirs.contains(name)) continue;
      yield* _walk(e);
    } else if (e is File) {
      yield e;
    }
  }
}

String _rel(File f, String root) =>
    f.path.substring(root.length + 1).replaceAll(r'\', '/');

String? _read(File f) {
  try {
    return const Utf8Decoder(
      allowMalformed: false,
    ).convert(f.readAsBytesSync());
  } on FormatException {
    return null;
  }
}

RenamePlan planRename(Directory root, String from, String to) {
  if (from == to) return RenamePlan([], {}, {});
  final r = root.absolute.path.replaceAll(RegExp(r'/+$'), '');
  final changed = <String>[];
  final moved = <String, String>{};
  final fileMoves = <String, String>{};
  for (final f in _walk(Directory(r))) {
    final rel = _rel(f, r);
    if (_selfFiles.contains(rel)) continue;
    final name = rel.split('/').last;
    final newRel = _movePath(rel, from, to);
    if (newRel != rel) {
      fileMoves[rel] = newRel;
      final a = rel.split('/'), b = newRel.split('/');
      var i = 0;
      while (a[i] == b[i]) {
        i++;
      }
      // Topmost changed segment: the directory, or the file itself.
      moved[a.sublist(0, i + 1).join('/')] = b.sublist(0, i + 1).join('/');
    }
    if (_isSecret(name) || _binaryExtensions.contains(_ext(name))) continue;
    final text = _read(f);
    if (text != null && _rewrite(text, rel, from, to) != text) changed.add(rel);
  }
  // rename(2) silently replaces an existing target; refuse before any write.
  final dests = <String>{};
  for (final e in _movedPrefixes(fileMoves).entries) {
    if (!dests.add(e.value)) {
      throw StateError('Two paths would move to ${e.value}.');
    }
    if (FileSystemEntity.typeSync('$r/${e.value}', followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw StateError('Cannot move ${e.key}: ${e.value} already exists.');
    }
  }
  changed.sort();
  return RenamePlan(changed, moved, fileMoves);
}

/// Every path prefix (directory or file) a move changes -> its new prefix.
/// Moves rename segments in place, so old and new have equal depth.
Map<String, String> _movedPrefixes(Map<String, String> fileMoves) {
  final out = <String, String>{};
  for (final e in fileMoves.entries) {
    final a = e.key.split('/'), b = e.value.split('/');
    for (var i = 1; i <= a.length; i++) {
      final from = a.sublist(0, i).join('/'), to = b.sublist(0, i).join('/');
      if (from != to) out[from] = to;
    }
  }
  return out;
}

// Moves what the file walk skipped (caches, links) into [dest], then removes
// [src], so no old directory survives next to the renamed one.
void _mergeRest(Directory src, String dest) {
  Directory(dest).createSync(recursive: true);
  for (final e in src.listSync(followLinks: false)) {
    final t = '$dest/${e.uri.pathSegments.where((s) => s.isNotEmpty).last}';
    final type = FileSystemEntity.typeSync(t, followLinks: false);
    if (e is Directory && type == FileSystemEntityType.directory) {
      _mergeRest(e, t);
    } else if (type != FileSystemEntityType.notFound) {
      throw StateError('Cannot move ${e.path}: $t already exists.');
    } else {
      e.renameSync(t);
    }
  }
  src.deleteSync();
}

String _ext(String name) {
  final i = name.lastIndexOf('.');
  return i <= 0 ? '' : name.substring(i);
}

Future<void> applyRename(
  Directory root,
  RenamePlan plan,
  String from,
  String to,
) async {
  final r = root.absolute.path.replaceAll(RegExp(r'/+$'), '');
  // Rewrite content first (old paths), then move.
  for (final rel in plan.changedFiles) {
    final f = File('$r/$rel');
    f.writeAsBytesSync(
      const Utf8Encoder().convert(_rewrite(_read(f)!, rel, from, to)),
    );
  }
  for (final e in plan.fileMoves.entries) {
    final dest = File('$r/${e.value}');
    dest.parent.createSync(recursive: true);
    File('$r/${e.key}').renameSync(dest.path);
  }
  // Deepest first, so nested moves (kotlin/dev/{o}/) land before their parent.
  final dirs = _movedPrefixes(plan.fileMoves)
      .entries
      .where((e) => !plan.fileMoves.containsKey(e.key))
      .toList()
    ..sort((a, b) => b.key.length.compareTo(a.key.length));
  for (final e in dirs) {
    final old = Directory('$r/${e.key}');
    if (old.existsSync()) _mergeRest(old, '$r/${e.value}');
  }
}
