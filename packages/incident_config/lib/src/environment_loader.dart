/// Layered settings: `config.yaml` < `.env` < the real process environment.
/// Later layers win, so a platform-injected secret always beats a file.
library;

import 'dart:io';

import 'package:yaml/yaml.dart';

/// Every failure surfaces as a [StateError] carrying only the bare message:
/// a [YamlException]'s `toString` quotes the offending span of the file, and
/// that span can hold a secret such as `JIRA_API_TOKEN`.
Map<String, String> loadEnvironment({
  String configPath = 'config.yaml',
  String envPath = '.env',
  Map<String, String>? platformEnvironment,
}) {
  try {
    return {
      ..._readYaml(configPath),
      ..._readDotenv(envPath),
      ...(platformEnvironment ?? Platform.environment),
    };
  } on YamlException catch (e) {
    throw StateError('$configPath: ${e.message}');
  } on FileSystemException catch (e) {
    throw StateError('${e.path ?? 'config'}: ${e.message}');
  }
}

Map<String, String> _readYaml(String path) {
  final file = File(path);
  if (!file.existsSync()) return {};
  final doc = loadYaml(file.readAsStringSync());
  if (doc == null) return {};
  if (doc is! YamlMap) {
    throw StateError('config.yaml must be a flat map of KEY: value');
  }
  final out = <String, String>{};
  for (final entry in doc.entries) {
    final value = entry.value;
    // A nested value would stringify to YAML-ish noise and fail far from here.
    if (value is YamlMap || value is YamlList) {
      throw StateError('config.yaml: ${entry.key} must be a single value');
    }
    if (value != null) out['${entry.key}'] = '$value';
  }
  return out;
}

Map<String, String> _readDotenv(String path) {
  final file = File(path);
  if (!file.existsSync()) return {};
  final out = <String, String>{};
  final lines = file.readAsLinesSync();
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('export ')) line = line.substring(7).trimLeft();
    final eq = line.indexOf('=');
    if (eq < 0) throw StateError('.env line ${i + 1} has no "="');
    var value = line.substring(eq + 1).trim();
    if (value.length >= 2 &&
        (value.startsWith('"') || value.startsWith("'")) &&
        value.endsWith(value[0])) {
      value = value.substring(1, value.length - 1);
    }
    out[line.substring(0, eq).trim()] = value;
  }
  return out;
}
