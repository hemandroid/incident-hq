import 'package:incident_config/incident_config.dart' show loadEnvironment;
import 'package:path/path.dart' as p;

/// A server folder's merged settings; a [StateError] names what is missing.
Map<String, String> loadServerSettings(String dir) => loadEnvironment(
      configPath: p.join(dir, 'config.yaml'),
      envPath: p.join(dir, '.env'),
    );
