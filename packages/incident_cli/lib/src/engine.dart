/// The compiled server engine, as this CLI sees it: a binary to find, fetch
/// and run. The CLI never holds the engine's source; the two talk only through
/// the binary's command line and its one-line JSON test-crash result.
library;

import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:incident_config/incident_config.dart' show chmodPrivate;
import 'package:path/path.dart' as p;

import 'product.dart';
import 'templates.dart' show serverImage;
import 'test_crash.dart';

/// No engine binary to run. A [StateError], so every command's existing
/// `on StateError` handler prints it as is.
class EngineMissing extends StateError {
  EngineMissing(super.message);
}

abstract final class Engine {
  /// Points at a locally built engine; skips `engine fetch`.
  static const binaryVariable = 'INCIDENT_ENGINE_BINARY';

  /// This machine as release assets name it: `macos-arm64`, `linux-x64`, ...
  static String get platformName => '${Abi.current()}'.replaceAll('_', '-');

  /// The platforms a compiled engine is released for. Intel Macs are not one.
  static const supportedPlatforms = {'macos-arm64', 'linux-x64', 'linux-arm64'};

  static File locate(Directory project, {Map<String, String>? env}) {
    final override = (env ?? Platform.environment)[binaryVariable];
    if (override != null &&
        override.isNotEmpty &&
        _isExecutable(File(override))) {
      return File(override);
    }
    final fetched = _installed(project, engineVersion);
    if (fetched.existsSync()) return fetched;
    throw EngineMissing('The server engine is not installed. Run '
        '$productName engine fetch in ${project.path}, or set $binaryVariable.');
  }

  /// Downloads this machine's engine from the public release, checks it
  /// against the release's SHA256SUMS, and installs it only when it matches.
  static Future<File> fetch(Directory project,
      {required String version,
      required String repo,
      String? platform,
      http.Client? client}) async {
    if (repo.isEmpty) {
      throw StateError(
          'Set public_repo in product.yaml before fetching the engine.');
    }
    platform ??= platformName;
    if (!supportedPlatforms.contains(platform)) {
      throw StateError('The server engine does not run on $platform. '
          'Supported: macOS on Apple silicon, Linux x64 and Linux arm64. '
          'On other machines, deploy the container image '
          '${serverImage(repo: repo, version: version)} instead.');
    }
    final asset = 'server-$platform';
    final base = 'https://github.com/$repo/releases/download/server-v$version';
    final c = client ?? http.Client();
    final http.Response binary, sums;
    try {
      binary = await _download(c, '$base/$asset');
      sums = await _download(c, '$base/SHA256SUMS');
    } finally {
      if (client == null) c.close();
    }

    final expected = _expectedHash(sums.body, asset);
    if (expected == null || '${sha256.convert(binary.bodyBytes)}' != expected) {
      throw StateError('The downloaded engine does not match SHA256SUMS. '
          'Nothing was installed. Run $productName engine fetch again; if it '
          'fails again, report it at https://github.com/$repo/issues.');
    }
    final file = _installed(project, version);
    final partial = File('${file.path}.partial');
    partial.parent.createSync(recursive: true);
    partial.writeAsBytesSync(binary.bodyBytes);
    chmodPrivate(partial.path, 0x1ED); // 0755
    return partial.renameSync(file.path);
  }

  /// Runs the engine's `--test-crash` in [project] and reads its one line.
  static Future<TestCrashOutcome> testCrash(File binary, Directory project,
      {Map<String, String>? env}) async {
    const noResult = TestCrashOutcome.fail(
        'The server engine gave no result. Run $productName engine fetch again.');
    final ProcessResult result;
    try {
      result = await Process.run(binary.path, ['--test-crash'],
          workingDirectory: project.path, environment: env);
    } on ProcessException {
      return noResult;
    }
    // The engine logs to stderr; pass it on, as a local server run would.
    stderr.write(result.stderr);
    try {
      final line = const LineSplitter().convert('${result.stdout}').first;
      final json = jsonDecode(line) as Map<String, Object?>;
      final message = json['message'] as String;
      if (json['ok'] != true) return TestCrashOutcome.fail(message);
      return TestCrashOutcome.ok(
        message,
        ticketUrl: json['ticketUrl'] as String?,
        slackChannel: json['slackChannel'] as String?,
        // Older engines send no `repeat`; they word a repeat as
        // "Same bug as <url>: comment added."
        isRepeat: json['repeat'] as bool? ?? message.startsWith('Same bug as '),
      );
    } on Object {
      // No line, not JSON, or the wrong shape: all mean no usable result.
      return noResult;
    }
  }

  static File _installed(Directory project, String version) =>
      File(p.join(project.path, '.engine', version, 'server'));

  static bool _isExecutable(File file) {
    final stat = file.statSync();
    return stat.type == FileSystemEntityType.file &&
        (Platform.isWindows || stat.mode & 0x49 != 0); // any x bit
  }

  static Future<http.Response> _download(http.Client c, String url) async {
    final http.Response response;
    try {
      response = await c.get(Uri.parse(url));
    } on Exception {
      throw StateError('Cannot reach github.com. Check your connection, then '
          'run $productName engine fetch again.');
    }
    if (response.statusCode != 200) {
      throw StateError('Cannot download $url (HTTP ${response.statusCode}). '
          'Check public_repo and engine_version in product.yaml.');
    }
    return response;
  }

  /// The hash `sha256sum` printed for [asset], or null when it is not listed.
  static String? _expectedHash(String sums, String asset) {
    for (final line in const LineSplitter().convert(sums)) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.length == 2 && parts[1].replaceFirst('*', '') == asset) {
        return parts[0].toLowerCase();
      }
    }
    return null;
  }
}
