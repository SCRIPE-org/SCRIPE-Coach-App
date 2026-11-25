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
  test(
    'redacts refreshToken, accessToken, and twoFactorPendingToken in JSON',
    () {
      const body =
          '{"accessToken":"eyJhbGciOiJIUzI1NiJ9.payload.sig",'
          '"refreshToken":"rt_9f8e7d6c5b4a",'
          '"twoFactorPendingToken":"tfa_secret_ticket",'
          '"tokenType":"bearer","expiresIn":3600}';
      final out = AppLogger.redact(body);
      expect(out.contains('eyJhbGciOiJIUzI1NiJ9.payload.sig'), isFalse);
      expect(out.contains('rt_9f8e7d6c5b4a'), isFalse);
      expect(out.contains('tfa_secret_ticket'), isFalse);
      expect(out, contains('"accessToken":"[REDACTED]"'));
      expect(out, contains('"refreshToken":"[REDACTED]"'));
      expect(out, contains('"twoFactorPendingToken":"[REDACTED]"'));
      expect(out, contains('"expiresIn":3600')); // untouched, non-sensitive
    },
  );

  // Edge case: mixed-case field name and header value, plus generous
  // whitespace around the colon -- a raw dio LogInterceptor dump won't
  // always be minified JSON.
  test('redacts regardless of field-name casing and colon spacing', () {
    const line =
        '"PASSWORD"   :   "Sup3r Secret!" authorization: bearer abc-123_def';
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

  test(
    'redacts currentPassword, newPassword, confirmPassword, and manualEntryKey',
    () {
      const line =
          '{"currentPassword":"old1","newPassword":"new1",'
          '"confirmPassword":"new1","manualEntryKey":"JBSWY3DPEHPK3PXP"}';
      final out = AppLogger.redact(line);
      expect(out, contains('"currentPassword":"[REDACTED]"'));
      expect(out, contains('"newPassword":"[REDACTED]"'));
      expect(out, contains('"confirmPassword":"[REDACTED]"'));
      expect(out, contains('"manualEntryKey":"[REDACTED]"'));
      expect(out.contains('JBSWY3DPEHPK3PXP'), isFalse);
    },
  );

  group('bare 64-char hex keys (the database encryption key shape)', () {
    // Defense in depth only -- the primary control is that
    // `DatabaseOpener` never puts the key into an exception in the first
    // place (see `DatabaseOpener.applyKey`), because the same exception
    // also reaches `CrashReporter.report`, which this class has no say
    // over. This covers a future log line that carelessly interpolates one.
    final dbKey = List.generate(64, (i) => '0123456789abcdef'[i % 16]).join();

    test('redacts a 64-character lowercase hex string', () {
      final out = AppLogger.redact('PRAGMA key = "x\'$dbKey\'";');
      expect(out.contains(dbKey), isFalse);
      expect(out, contains('[REDACTED]'));
    });

    test('leaves a longer hex blob completely alone', () {
      // The `\b` anchors matter: without them the first 64 characters of a
      // 128-character signature would be chopped out and replaced,
      // corrupting a value that was never a key.
      final long = dbKey * 2;
      expect(AppLogger.redact('sig=$long'), 'sig=$long');
    });

    test('leaves a 63-character hex string alone', () {
      final short = dbKey.substring(0, 63);
      expect(AppLogger.redact('id=$short'), 'id=$short');
    });
  });
}
