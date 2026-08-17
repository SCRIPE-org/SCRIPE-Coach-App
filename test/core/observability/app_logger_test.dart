import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/observability/app_logger.dart';

void main() {
  test('redacts bearer tokens and passwords', () {
    const line = 'Authorization: Bearer abc.def.ghi password":"hunter2"';
    final out = AppLogger.redact(line);
    expect(out.contains('abc.def.ghi'), isFalse);
    expect(out.contains('hunter2'), isFalse);
    expect(out, contains('[REDACTED]'));
  });

  // Edge case: a dio interceptor logging a full JSON auth response body
  // (both refreshToken and accessToken present, correctly double-quoted
  // key), plus an unrelated field that must survive untouched.
  test('redacts refreshToken and accessToken in a JSON response body', () {
    const body =
        '{"accessToken":"eyJhbGciOiJIUzI1NiJ9.payload.sig",'
        '"refreshToken":"rt_9f8e7d6c5b4a","tokenType":"bearer","expiresIn":3600}';
    final out = AppLogger.redact(body);
    expect(out.contains('eyJhbGciOiJIUzI1NiJ9.payload.sig'), isFalse);
    expect(out.contains('rt_9f8e7d6c5b4a'), isFalse);
    expect(out, contains('"accessToken":"[REDACTED]"'));
    expect(out, contains('"refreshToken":"[REDACTED]"'));
    expect(out, contains('"expiresIn":3600')); // untouched, non-sensitive
  });

  // Edge case: mixed-case field name and header value, plus generous
  // whitespace around the colon -- a raw dio LogInterceptor dump won't
  // always be minified JSON.
  test('redacts regardless of field-name casing and colon spacing', () {
    const line = '"PASSWORD"   :   "Sup3r Secret!" authorization: bearer abc-123_def';
    final out = AppLogger.redact(line);
    expect(out.contains('Sup3r Secret!'), isFalse);
    expect(out.contains('abc-123_def'), isFalse);
  });

  test('leaves non-sensitive text untouched', () {
    const line = 'GET /api/v1/players 200 in 42ms';
    expect(AppLogger.redact(line), line);
  });

  // Regression: a compound field name like "oldPassword" is a common
  // password-change payload key. Without a word boundary before the
  // alternation, the optional leading quote let the match start mid-word
  // (at the "P" of "Password"), stranding "old outside the replacement
  // and corrupting the output (e.g. `"old"Password":"[REDACTED]"`).
  // Correct behavior: since "oldPassword" isn't one of the three literal
  // field names this utility targets, it must be left completely
  // untouched -- not redacted, and definitely not corrupted.
  test('leaves compound field names like oldPassword untouched', () {
    const line = '"oldPassword":"secret"';
    expect(AppLogger.redact(line), line);
  });
}
