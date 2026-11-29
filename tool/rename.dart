import 'dart:io';

import 'rename_lib.dart';

Future<void> main(List<String> args) async {
  // A mistyped flag must not fall through to a real rename.
  if (args.any((a) => a != '--dry-run')) {
    stderr.writeln('Usage: dart run tool/rename.dart [--dry-run]');
    exit(64);
  }
  final dry = args.isNotEmpty;
  final root = Directory.current;
  final file = File('${root.path}/product.yaml');
  if (!file.existsSync()) {
    stderr.writeln('product.yaml not found. Run from the repo root.');
    exit(64);
  }
  final text = file.readAsStringSync();
  final to = productField(text, 'name'), from = productField(text, 'current');
  if (to == null ||
      from == null ||
      !RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(to)) {
    stderr.writeln('Invalid product.yaml: name must match ^[a-z][a-z0-9_]*\$.');
    exit(64);
  }
  if (to == from) {
    print('Nothing to rename.');
    return;
  }
  final RenamePlan plan;
  try {
    plan = planRename(root, from, to);
  } on StateError catch (e) {
    stderr.writeln('Rename refused: ${e.message}');
    exit(1);
  }
  // The repository folder itself (incident-sdk -> raftix-sdk).
  final base = root.absolute.uri.pathSegments.where((s) => s.isNotEmpty).last;
  final newBase = renameText(base, from, to);
  final newRoot = '${root.absolute.parent.path}/$newBase';
  if (dry) {
    print('Dry run: $from -> $to');
    if (newBase != base) print('Repository folder: $base -> $newBase');
    print('Files with content changes (${plan.changedFiles.length}):');
    plan.changedFiles.forEach((f) => print('  $f'));
    print('Moves (${plan.movedPaths.length}):');
    plan.movedPaths.forEach((a, b) => print('  $a -> $b'));
    return;
  }
  await applyRename(root, plan, from, to);
  // A name of another length re-wraps lines; keep Dart files formatted.
  final dart = [
    for (final f in plan.changedFiles)
      if (f.endsWith('.dart')) plan.fileMoves[f] ?? f,
  ];
  if (dart.isNotEmpty) {
    final r = Process.runSync(Platform.resolvedExecutable, ['format', ...dart],
        workingDirectory: root.path);
    if (r.exitCode != 0) print('dart format failed: ${r.stderr}');
  }
  // Re-read: the rename may have rewritten product.yaml's own comments.
  file.writeAsStringSync(
    file.readAsStringSync().replaceFirstMapped(
          RegExp(r'^current:\s*\S+', multiLine: true),
          (_) => 'current: $to',
        ),
  );
  print(
    'Renamed $from → $to in ${plan.changedFiles.length} files. '
    'Now run: flutter pub get, and dart pub get in packages/*. '
    'The contents of local files (.env, dart_defines.local.json, '
    'Config.local.xcconfig) were not changed: rename their '
    '${from.toUpperCase()}_ keys by hand.',
  );
  if (newBase == base) return;
  if (FileSystemEntity.typeSync(newRoot) != FileSystemEntityType.notFound) {
    print('Repository folder not renamed: $newRoot already exists.');
    return;
  }
  try {
    root.absolute.renameSync(newRoot);
  } on FileSystemException catch (e) {
    print('Repository folder not renamed (${e.message}). Rename $base to '
        '$newBase by hand, then run: git worktree repair');
    return;
  }
  // Moving a checkout breaks git's links to its worktrees; repair restores
  // them in both directions.
  if (Directory('$newRoot/.git').existsSync() ||
      File('$newRoot/.git').existsSync()) {
    Process.runSync('git', ['worktree', 'repair'], workingDirectory: newRoot);
  }
  print('Repository folder renamed. Now run: cd $newRoot');
}
