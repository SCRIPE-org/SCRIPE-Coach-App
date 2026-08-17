import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/theme/app_theme.dart';
import 'package:scripe_coach/core/theme/scripe_tokens.dart';

void main() {
  test('both themes expose ScripeTokens and honor the Lime rule', () {
    final dark = AppTheme.dark();
    final tokens = dark.extension<ScripeTokens>()!;
    expect(tokens.signal, const Color(0xFFC6FF00));
    // On a Lime fill the foreground is Ink, never white:
    expect(dark.colorScheme.onPrimary, const Color(0xFF0D0D0E));
    expect(AppTheme.light().extension<ScripeTokens>(), isNotNull);
  });
}
