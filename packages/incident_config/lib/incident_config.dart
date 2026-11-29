/// Configuration schema and helpers shared by the setup CLI and the server.
library;

export 'src/config.dart';
export 'src/environment_loader.dart';
export 'src/file_mode.dart';
export 'src/text.dart' show constantTimeEquals;

/// A 7 to 40 character hex commit SHA, in either case.
///
/// A commit SHA from an incident is untrusted input; only this shape may
/// reach a file path.
final RegExp validCommitSha = RegExp(r'^[0-9a-fA-F]{7,40}$');
