import 'package:flutter_test/flutter_test.dart';
import 'package:incident_sdk/src/incident.dart';

void main() {
  test('serialises wire format v2 with runtime dart', () {
    final json = Incident(
      id: 'i1',
      capturedAt: DateTime.utc(2026, 1, 1),
      source: IncidentSource.manual,
      error: 'e',
      stackTrace: 's',
      appVersion: '1.0.0',
      commitSha: 'abc',
      platform: 'android',
    ).toJson();

    expect(json['schema'], 2);
    expect(json['runtime'], 'dart');
  });
}
