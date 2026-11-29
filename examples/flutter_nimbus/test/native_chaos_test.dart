import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_nimbus/chaos/native_chaos.dart';
import 'package:flutter_nimbus/main.dart';
import 'package:flutter_test/flutter_test.dart';

const _native = [
  'Crash main thread',
  'Crash background thread',
  'Freeze main thread (ANR)',
];
const _ffi = 'C crash via FFI (null pointer)';

void main() {
  final calls = <String>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('nimbus/chaos'), (
      call,
    ) async {
      calls.add(call.method);
      return null;
    });
  });

  test('NativeChaos calls the matching channel methods', () async {
    await NativeChaos.crashMain();
    await NativeChaos.crashBackground();
    await NativeChaos.freezeMain();
    expect(calls, ['crashMain', 'crashBackground', 'freezeMain']);
  });

  testWidgets('Native section triggers each channel method per platform', (
    tester,
  ) async {
    const titles = {
      TargetPlatform.android: 'Native (Android)',
      TargetPlatform.iOS: 'Native (iOS)',
    };
    for (final MapEntry(key: platform, value: title) in titles.entries) {
      calls.clear();
      debugDefaultTargetPlatformOverride = platform;
      try {
        await tester.pumpWidget(const NimbusApp());
        expect(find.text(title), findsOneWidget, reason: '$platform');
        for (final other in titles.values.where((t) => t != title)) {
          expect(find.text(other), findsNothing, reason: '$platform');
        }
        for (final label in _native) {
          await tester.ensureVisible(find.text(label));
          await tester.tap(find.text(label));
        }
        expect(calls, ['crashMain', 'crashBackground', 'freezeMain'],
            reason: '$platform');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
      // Unmount so the next platform builds a fresh app; re-pumping the same
      // const NimbusApp would reuse the old element tree.
      await tester.pumpWidget(const SizedBox());
    }
  });

  // Tapping it would dlopen libnimbus_chaos.so, which only exists in the APK.
  testWidgets('the FFI crash entry is listed on Android only', (tester) async {
    await tester.pumpWidget(const NimbusApp());
    await tester.ensureVisible(find.text(_ffi));
    expect(find.text(_ffi), findsOneWidget);
  });

  testWidgets('Native section is hidden on other platforms', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      await tester.pumpWidget(const NimbusApp());
      expect(find.text('Native (Android)'), findsNothing);
      expect(find.text('Native (iOS)'), findsNothing);
      for (final label in [..._native, _ffi]) {
        expect(find.text(label), findsNothing);
      }
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('a missing channel handler surfaces as an error', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('nimbus/chaos'), null);
    await expectLater(
        NativeChaos.crashMain(), throwsA(isA<MissingPluginException>()));
  });
}
