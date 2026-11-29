/// Terminal look of the setup wizard: the pipeline strip
/// "app - server - AI - Jira - Slack", step headers, check lines, the recap.
/// Colour, glyphs, the spinner and in-place redraws are used only on a real
/// terminal; with NO_COLOR, TERM=dumb or piped output the same facts print as
/// plain ASCII lines, so CI logs and SSH sessions stay readable.
library;

import 'dart:async';
import 'dart:io';

enum NodeState { ok, fail, pending }

/// Strip order. Step 1 sets `server`, 2 `AI`, 3 `Jira`, 4 `Slack`; the test
/// crash at the end sets `app`.
const pipelineNodes = ['app', 'server', 'AI', 'Jira', 'Slack'];

/// One line, e.g. `✓ app ─ ✓ server ─ ○ AI ─ ○ Jira ─ ○ Slack`.
/// [plain] swaps the glyphs for `[ok]`, `[!!]`, `[  ]` (one width) and drops all colour.
String renderStrip(List<NodeState> states, {required bool plain}) {
  assert(states.length == pipelineNodes.length);
  final sep = plain ? '-' : '─';
  return [
    for (var i = 0; i < pipelineNodes.length; i++)
      '${_mark(states[i], plain)} ${pipelineNodes[i]}',
  ].join(' $sep ');
}

String _mark(NodeState s, bool plain) => switch ((s, plain)) {
      (NodeState.ok, true) => '[ok]',
      (NodeState.fail, true) => '[!!]',
      (NodeState.pending, true) => '[  ]',
      (NodeState.ok, false) => '\x1B[32m✓\x1B[0m',
      (NodeState.fail, false) => '\x1B[31m✗\x1B[0m',
      (NodeState.pending, false) => '\x1B[2m○\x1B[0m',
    };

/// `Step 3 of 6 · Jira` and, under it, what the step is for.
String renderStepHeader(
  int n,
  int total,
  String title,
  String purpose, {
  required bool plain,
}) =>
    plain
        ? 'Step $n of $total - $title\n  $purpose'
        : '\x1B[1mStep $n of $total · $title\x1B[0m\n  \x1B[2m$purpose\x1B[0m';

class Ui {
  Ui({
    required this.plain,
    required this.emit,
    StringSink? live,
    this.frameDelay = const Duration(milliseconds: 90),
  }) : _live = live ?? stdout;

  /// Reads NO_COLOR, TERM and whether stdout is a terminal.
  factory Ui.detect(void Function(String) emit) {
    final env = Platform.environment;
    final plain = (env['NO_COLOR'] ?? '').isNotEmpty ||
        env['TERM'] == 'dumb' ||
        !stdout.hasTerminal;
    return Ui(plain: plain, emit: emit);
  }

  final bool plain;

  /// Where finished lines go (the prompter's output, so ordering holds).
  final void Function(String) emit;
  final StringSink _live;
  final Duration frameDelay;

  /// Check state of each [pipelineNodes] entry, updated as steps pass.
  final states = List.filled(pipelineNodes.length, NodeState.pending);

  void strip() => emit(renderStrip(states, plain: plain));

  /// A blank line first, so each step stands apart.
  void header(int n, int total, String title, String purpose) =>
      emit('\n${renderStepHeader(n, total, title, purpose, plain: plain)}');

  /// Helper text shown with a prompt.
  void hint(String text) => emit(plain ? '  ($text)' : '  \x1B[2m$text\x1B[0m');

  String ok(String m) => '${_mark(NodeState.ok, plain)} $m';
  String bad(String m) => '${_mark(NodeState.fail, plain)} $m';

  /// Runs [work] behind a spinner. Plain output prints nothing while waiting.
  Future<T> spin<T>(String label, Future<T> Function() work) async {
    if (plain) return work();
    const frames = ['⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏'];
    var i = 0;
    final timer = Timer.periodic(frameDelay, (_) {
      _live.write('\r${frames[i++ % frames.length]} $label');
    });
    _live.write('\r${frames[0]} $label');
    try {
      return await work();
    } finally {
      timer.cancel();
      _live.write('\r\x1B[K');
    }
  }

  /// Fills the strip node by node from empty to [target] (a terminal only;
  /// plain output prints the final strip once).
  Future<void> fill(List<NodeState> target) async {
    if (plain) return emit(renderStrip(target, plain: true));
    final shown = List.filled(target.length, NodeState.pending);
    for (var i = 0; i < target.length; i++) {
      shown[i] = target[i];
      _live.write('\r${renderStrip(shown, plain: false)}');
      await Future<void>.delayed(frameDelay * 3);
    }
    _live.write('\n');
  }

  /// Two columns, label padded to the longest.
  String table(List<(String, String)> rows) {
    final w = rows.fold(0, (m, r) => r.$1.length > m ? r.$1.length : m);
    return [for (final (k, v) in rows) '  ${k.padRight(w)}  $v'].join('\n');
  }
}

/// Secrets never print: only whether one is set.
String mask(String? secret) =>
    secret == null || secret.isEmpty ? '-' : '********';
