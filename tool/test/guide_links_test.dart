import 'dart:io';

import 'package:test/test.dart';

/// A Markdown link target with no scheme (`http:`, `mailto:`, ...) that is not
/// a bare `#anchor`.
final _link = RegExp(r'\]\(([^)\s]+)\)');

List<File> _docs(Directory root) => [
      ...Directory('${root.path}/guide')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.md')),
      File('${root.path}/README.md'),
      ...Directory('${root.path}/packages')
          .listSync()
          .whereType<Directory>()
          .map((d) => File('${d.path}/README.md'))
          .where((f) => f.existsSync()),
    ];

/// Links in [file] that point at nothing, as `file -> target`.
List<String> brokenLinks(File file) {
  final broken = <String>[];
  for (final m in _link.allMatches(file.readAsStringSync())) {
    final target = m.group(1)!;
    if (target.startsWith('#') ||
        RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(target)) {
      continue;
    }
    final path = target.split('#').first;
    final resolved = Uri.directory(file.parent.path).resolve(path).toFilePath();
    if (!File(resolved).existsSync() && !Directory(resolved).existsSync()) {
      broken.add('${file.path} -> $target');
    }
  }
  return broken;
}

void main() {
  test('every relative link in the guide and READMEs resolves', () {
    final root = Directory('..').absolute;
    final broken = [for (final f in _docs(root)) ...brokenLinks(f)];
    expect(broken, isEmpty);
  });

  test('a broken link is reported', () {
    final dir = Directory.systemTemp.createTempSync('guide_links');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/a.md').writeAsStringSync(
        '[ok](b.md#x) [web](https://x.y) [top](#t) [bad](missing.md)');
    File('${dir.path}/b.md').writeAsStringSync('');
    expect(brokenLinks(File('${dir.path}/a.md')),
        ['${dir.path}/a.md -> missing.md']);
  });
}
