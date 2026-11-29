import 'package:incident_config/incident_config.dart';
import 'package:test/test.dart';

void main() {
  test('constantTimeEquals matches only the identical token', () {
    expect(constantTimeEquals('fake-token', 'fake-token'), isTrue);
    expect(constantTimeEquals('fake-tokex', 'fake-token'), isFalse);
    expect(constantTimeEquals('fake-toke', 'fake-token'), isFalse);
    expect(constantTimeEquals('', 'fake-token'), isFalse);
  });

  test('validCommitSha accepts 7 to 40 hex characters only', () {
    expect(validCommitSha.hasMatch('abc1234'), isTrue);
    expect(
      validCommitSha.hasMatch('ABCDEF0123456789abcdef0123456789abcdef01'),
      isTrue,
    );
    expect(validCommitSha.hasMatch('abc123'), isFalse);
    expect(validCommitSha.hasMatch('a' * 41), isFalse);
    expect(validCommitSha.hasMatch('../../etc'), isFalse);
    expect(validCommitSha.hasMatch('abc1234\n'), isFalse);
  });
}
