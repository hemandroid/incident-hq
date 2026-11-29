import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_nimbus/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows four chaos buttons without the SDK', (tester) async {
    await tester.pumpWidget(const NimbusApp());
    expect(find.text('Nimbus chaos'), findsWidgets);
    for (final label in [
      'Framework error',
      'Async error',
      'Freeze UI',
      'Report handled error',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('SDK not configured'), findsOneWidget);
  });

  testWidgets('Framework error throws RangeError while building', (
    tester,
  ) async {
    await tester.pumpWidget(const NimbusApp());
    await tester.tap(find.text('Framework error'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isA<RangeError>());
  });

  testWidgets('Async error raises an uncaught StateError', (tester) async {
    await tester.pumpWidget(const NimbusApp());
    final errors = <Object>[];
    // The handler runs on the real event loop inside a guarded zone, so the
    // fire-and-forget Future's error is observable instead of failing the test.
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Async error'),
    );
    await tester.runAsync(() async {
      runZonedGuarded(button.onPressed!, (error, _) => errors.add(error));
      await Future<void>.delayed(Duration.zero);
    });
    expect(errors, hasLength(1));
    expect(
      errors.single,
      isA<StateError>().having(
        (e) => e.message,
        'message',
        'Checkout sync failed',
      ),
    );
  });

  testWidgets('Report handled error is a no-op without SDK init', (
    tester,
  ) async {
    await tester.pumpWidget(const NimbusApp());
    await tester.tap(find.text('Report handled error'));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
