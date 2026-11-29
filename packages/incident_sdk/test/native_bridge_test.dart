import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:incident_sdk/src/native_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dev.incident/native');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<String?> init() => NativeBridge().init(
        endpoint: 'https://example.test/ingest',
        appToken: 'fake-token',
        appVersion: '1.2.3',
        commitSha: 'abc123',
        uiWatchdog: true,
      );

  test('sends the five arguments and returns null once started', () async {
    MethodCall? seen;
    messenger.setMockMethodCallHandler(channel, (call) async {
      seen = call;
      return true;
    });

    expect(await init(), isNull);
    expect(seen!.method, 'init');
    expect(seen!.arguments, {
      'endpoint': 'https://example.test/ingest',
      'appToken': 'fake-token',
      'appVersion': '1.2.3',
      'commitSha': 'abc123',
      'uiWatchdog': true,
    });
  });

  test('returns null without a plugin: a pure-Dart host is not a fault',
      () async {
    expect(await init(), isNull);
  });

  test('reports a native side that answers false', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => false);
    expect(await init(), 'native init returned false');
  });

  test('returns the code and message when the platform side throws', () async {
    messenger.setMockMethodCallHandler(
        channel,
        (call) async =>
            throw PlatformException(code: 'boom', message: 'bad endpoint'));
    expect(await init(), 'boom: bad endpoint');
  });
}
