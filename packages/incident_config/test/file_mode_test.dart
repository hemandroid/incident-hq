@TestOn('!windows')
library;

import 'dart:io';

import 'package:incident_config/src/file_mode.dart';
import 'package:test/test.dart';

void main() {
  test('sets the mode without spawning a process', () {
    final tmp = Directory.systemTemp.createTempSync('file_mode_test');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final file = File('${tmp.path}/x')..createSync();
    chmodPrivate(file.path, 0x180);
    expect(file.statSync().mode & 0x1ff, 0x180);
  });

  test('a missing path throws FileSystemException', () {
    expect(
      () => chmodPrivate('/nonexistent/${'x' * 8}', 0x180),
      throwsA(isA<FileSystemException>()),
    );
  });
}
