import 'dart:io';

import 'release_tag_lib.dart';

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('Usage: dart tool/release_tag.dart <tag>');
    exit(64);
  }
  try {
    print(releaseDirFor(Directory.current, args[0]));
  } on FormatException catch (e) {
    stderr.writeln(e.message);
    exit(1);
  }
}
