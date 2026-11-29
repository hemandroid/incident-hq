/// Comparison helpers for secrets.
library;

/// Compares a presented token with the expected one in constant time: `==`
/// leaks length and prefix to anyone who can measure the response.
bool constantTimeEquals(String presented, String expected) {
  if (presented.length != expected.length) return false;
  var diff = 0;
  for (var i = 0; i < presented.length; i++) {
    diff |= presented.codeUnitAt(i) ^ expected.codeUnitAt(i);
  }
  return diff == 0;
}
