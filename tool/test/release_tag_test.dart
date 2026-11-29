import 'dart:io';

import 'package:test/test.dart';

import '../release_tag_lib.dart';

void main() {
  late Directory root;

  void w(String p, String s) => File('${root.path}/$p')
    ..createSync(recursive: true)
    ..writeAsStringSync(s);

  void fixture({String product = 'acme', String v = '1.2.3'}) {
    w('product.yaml', 'name: $product\ncurrent: $product\n');
    for (final k in ['backend', 'cli', 'sdk']) {
      w('packages/acme_$k/pubspec.yaml', 'name: acme_$k\nversion: $v\n');
      w('packages/acme_$k/CHANGELOG.md', '# Changelog\n\n## $v\n- x\n');
    }
    w('android/acme-android/build.gradle.kts', 'val libraryVersion = "$v"\n');
    w('android/acme-android/CHANGELOG.md', '## $v\n');
    w('cpp/CMakeLists.txt', 'project(acme_native VERSION $v LANGUAGES C)\n');
    w('cpp/CHANGELOG.md', '## $v\n');
    w('AcmeApple.podspec', "Pod::Spec.new do |s|\n  s.version = '$v'\nend\n");
    w('ios/CHANGELOG.md', '## $v\n');
  }

  void refuses(String tag, String message) => expect(
        () => releaseDirFor(root, tag),
        throwsA(isA<FormatException>()
            .having((e) => e.message, 'message', message)),
      );

  setUp(() {
    root = Directory.systemTemp.createTempSync('release_tag_');
    fixture();
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('each tag form returns its package folder', () {
    expect(releaseDirFor(root, 'acme_backend-v1.2.3'), 'packages/acme_backend');
    expect(releaseDirFor(root, 'acme_cli-v1.2.3'), 'packages/acme_cli');
    expect(releaseDirFor(root, 'acme_sdk-v1.2.3'), 'packages/acme_sdk');
    expect(releaseDirFor(root, 'acme-android-v1.2.3'), 'android/acme-android');
    expect(releaseDirFor(root, 'acme-native-v1.2.3'), 'cpp');
    expect(releaseDirFor(root, '1.2.3'), 'ios');
  });

  test('a prerelease tag passes when version and changelog agree', () {
    fixture(v: '0.2.0-beta.1');
    expect(releaseDirFor(root, 'acme_sdk-v0.2.0-beta.1'), 'packages/acme_sdk');
  });

  test('refuses the placeholder product name', () {
    fixture(product: 'incident');
    refuses(
      'incident_sdk-v1.2.3',
      'Rename the product first: edit product.yaml and run dart run tool/rename.dart.',
    );
  });

  test('reads a CMake version with no LANGUAGES clause', () {
    w('cpp/CMakeLists.txt', 'project(acme_native VERSION 1.2.3)\n');
    expect(releaseDirFor(root, 'acme-native-v1.2.3'), 'cpp');
  });

  test('refuses a missing product.yaml', () {
    File('${root.path}/product.yaml').deleteSync();
    refuses('acme_sdk-v1.2.3', 'Missing product.yaml.');
  });

  test('refuses a product.yaml with no current: field', () {
    w('product.yaml', 'name: acme\n');
    refuses('acme_sdk-v1.2.3', 'product.yaml has no current: field.');
  });

  test('refuses an unknown tag', () {
    refuses('other-v1.2.3', 'Unknown release tag "other-v1.2.3".');
  });

  test('refuses a non-semantic version', () {
    refuses('acme_sdk-v1.2', '"1.2" is not a semantic version.');
    refuses('1.2.x', '"1.2.x" is not a semantic version.');
  });

  test('refuses a path-like version', () {
    refuses('acme_sdk-v../../x', '"../../x" is not a semantic version.');
  });

  test('refuses a missing version file', () {
    File('${root.path}/packages/acme_sdk/pubspec.yaml').deleteSync();
    refuses('acme_sdk-v1.2.3', 'Missing packages/acme_sdk/pubspec.yaml.');
    File('${root.path}/AcmeApple.podspec').deleteSync();
    refuses('1.2.3', 'Missing AcmeApple.podspec.');
  });

  test('refuses a version mismatch', () {
    refuses(
      'acme_sdk-v1.2.4',
      'Tag says 1.2.4 but packages/acme_sdk/pubspec.yaml says 1.2.3.',
    );
    refuses('1.2.4', 'Tag says 1.2.4 but AcmeApple.podspec says 1.2.3.');
  });

  test('refuses a changelog without the entry', () {
    w('packages/acme_sdk/CHANGELOG.md', '## 1.2.30\n');
    refuses(
      'acme_sdk-v1.2.3',
      'packages/acme_sdk/CHANGELOG.md has no "## 1.2.3" entry.',
    );
    File('${root.path}/ios/CHANGELOG.md').deleteSync();
    refuses('1.2.3', 'ios/CHANGELOG.md has no "## 1.2.3" entry.');
  });
}
