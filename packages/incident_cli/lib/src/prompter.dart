/// The terminal questions the wizard asks, behind one seam so tests script the
/// answers and the wizard never touches stdin.
library;

import 'package:mason_logger/mason_logger.dart';

abstract interface class Prompter {
  /// An empty answer returns [defaultValue], or `''` when there is none.
  String ask(String question, {String? defaultValue, bool secret = false});

  T choose<T>(
    String question,
    List<T> options, {
    T? defaultValue,
    String Function(T)? display,
  });

  bool confirm(String question, {bool defaultValue = true});
  void info(String m);
  void success(String m);
  void error(String m);
}

class MasonPrompter implements Prompter {
  MasonPrompter([Logger? logger]) : _logger = logger ?? Logger();

  final Logger _logger;

  @override
  String ask(String question, {String? defaultValue, bool secret = false}) =>
      _logger.prompt(question, defaultValue: defaultValue, hidden: secret);

  @override
  T choose<T>(
    String question,
    List<T> options, {
    T? defaultValue,
    String Function(T)? display,
  }) =>
      _logger.chooseOne<T>(question,
          choices: options, defaultValue: defaultValue, display: display);

  @override
  bool confirm(String question, {bool defaultValue = true}) =>
      _logger.confirm(question, defaultValue: defaultValue);

  @override
  void info(String m) => _logger.info(m);

  @override
  void success(String m) => _logger.success(m);

  @override
  void error(String m) => _logger.err(m);
}
