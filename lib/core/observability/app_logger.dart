import 'dart:developer' as developer;

import 'package:flutter/foundation.dart' show kReleaseMode;

/// Thin console logger. Every string it emits is passed through [redact]
/// first -- this is the last line of defense between a raw auth header or
/// JSON auth response and the device console / crash breadcrumbs.
///
/// No-ops entirely in release builds ([kReleaseMode]): nothing is written
/// to the console in a shipped build, redacted or not.
class AppLogger {
  const AppLogger();

  /// Matches an `Authorization: Bearer <token>` (or bare `Bearer <token>`)
  /// credential. Case-insensitive because the `Bearer` auth-scheme name is
  /// case-insensitive per RFC 7235, and third-party SDKs / proxies don't
  /// always send the canonical casing.
  ///
  /// The token character class covers standard and URL-safe base64
  /// alphabets (`A-Za-z0-9`, `-`, `_`, `+`, `/`) plus `.` for JWT segment
  /// separators and trailing `=` padding, so it catches JWTs and opaque
  /// bearer tokens alike.
  static final RegExp _bearerToken = RegExp(
    r'Bearer\s+[A-Za-z0-9\-_.+/]+=*',
    caseSensitive: false,
  );

  /// Matches a `"password" | "refreshToken" | "accessToken"` JSON field
  /// and its value.
  ///
  /// - The opening quote on the field name is optional (`"?`) so this
  ///   still catches a truncated/malformed dump where the leading quote
  ///   was cut off -- under-matching here means a leaked secret, so this
  ///   errs toward matching too much rather than too little.
  /// - `\b` word boundaries wrap the alternation so it can only start/end
  ///   matching at a real word boundary, not mid-identifier. Without this,
  ///   `"?` (optional quote) lets the engine start the match anywhere --
  ///   including at the `P` inside `"oldPassword"` -- which would match
  ///   `Password":"x"` on its own and strand the `"old` prefix outside the
  ///   replacement (`replaceAllMapped` then emits corrupted output like
  ///   `"old"Password":"[REDACTED]"`). `\b` between two word characters
  ///   (the `d` of `old` and the `P` of `Password`) never matches, so a
  ///   compound field like `oldPassword`/`newPassword` is correctly left
  ///   untouched instead of being partially, incorrectly redacted.
  /// - The field name is matched case-insensitively (`"Password"`,
  ///   `"PASSWORD"`, ... all count) since we can't rely on the producer
  ///   always emitting the canonical camelCase spelling.
  /// - `\s*` around the colon tolerates a raw (non-minified) dump from a
  ///   dio `LogInterceptor`, which pretty-prints with extra whitespace.
  /// - The value is matched with `(?:[^"\\]|\\.)*` rather than a naive
  ///   `[^"]*` so a backslash-escaped quote inside the secret (e.g. a
  ///   password containing `"`) doesn't terminate the match early and
  ///   leak the remainder of the value.
  static final RegExp _sensitiveJsonField = RegExp(
    r'"?\b(password|refreshToken|accessToken)\b"?\s*:\s*"(?:[^"\\]|\\.)*"',
    caseSensitive: false,
  );

  /// Redacts bearer tokens and password/refreshToken/accessToken JSON
  /// field values from [input], replacing the secret portion with
  /// `[REDACTED]`. Safe to call on any string, including ones with no
  /// secrets in them -- it's then a no-op.
  static String redact(String input) {
    var out = input.replaceAllMapped(_bearerToken, (_) => 'Bearer [REDACTED]');
    out = out.replaceAllMapped(_sensitiveJsonField, (m) => '"${m[1]}":"[REDACTED]"');
    return out;
  }

  /// Logs [message] (redacted) via `dart:developer`. No-ops in release
  /// builds.
  void log(String message) {
    if (kReleaseMode) return;
    developer.log(redact(message), name: 'scripe_coach');
  }

  /// Logs [error]/[stack] (redacted) via `dart:developer` at error level.
  /// No-ops in release builds -- crash reporting (see [CrashReporter]) is
  /// the release-mode path for surfacing errors.
  void error(Object error, StackTrace? stack) {
    if (kReleaseMode) return;
    developer.log(
      redact(error.toString()),
      name: 'scripe_coach',
      level: 1000,
      stackTrace: stack,
    );
  }
}
