import 'package:incident_cli/src/ui.dart';
import 'package:test/test.dart';

void main() {
  const ok = NodeState.ok, bad = NodeState.fail, wait = NodeState.pending;

  test('plain strip shows every state as ASCII, no escapes', () {
    final s = renderStrip([ok, bad, wait, ok, wait], plain: true);
    expect(s, '[ok] app - [!!] server - [  ] AI - [ok] Jira - [  ] Slack');
    expect(s, isNot(contains('\x1B')));
  });

  test('colour strip uses green tick, red cross, dim circle', () {
    final s = renderStrip([ok, bad, wait, wait, wait], plain: false);
    expect(s, contains('\x1B[32m✓\x1B[0m app'));
    expect(s, contains('\x1B[31m✗\x1B[0m server'));
    expect(s, contains('\x1B[2m○\x1B[0m AI'));
    expect(s, contains(' ─ '));
  });

  test('NO_COLOR-style plain Ui never emits escapes', () {
    final lines = <String>[];
    Ui(plain: true, emit: lines.add)
      ..header(3, 6, 'Jira', 'Where tickets go.')
      ..hint('a hint')
      ..strip();
    expect(lines.join('\n'), isNot(contains('\x1B')));
    expect(lines.first, '\nStep 3 of 6 - Jira\n  Where tickets go.');
  });

  test('step header names the step and its purpose', () {
    expect(renderStepHeader(3, 6, 'Jira', 'Tickets.', plain: false),
        allOf(contains('Step 3 of 6 · Jira'), contains('Tickets.')));
  });

  test('mask never reveals a secret', () {
    expect(mask('abc123'), '********');
    expect(mask(null), '-');
  });

  test('plain spin and fill print no redraw output', () async {
    final lines = <String>[];
    final ui = Ui(plain: true, emit: lines.add);
    expect(await ui.spin('x', () async => 7), 7);
    await ui.fill([ok, ok, ok, ok, ok]);
    expect(
        lines, ['[ok] app - [ok] server - [ok] AI - [ok] Jira - [ok] Slack']);
  });
}
