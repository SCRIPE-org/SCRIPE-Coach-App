import 'package:flutter/material.dart';

import 'package:scripe_coach/core/theme/scripe_tokens.dart';

/// Builds the app's [ThemeData], with [ScripeTokens] attached as a
/// [ThemeExtension].
///
/// This file (together with [ScripeTokens]) is the single swap point for
/// importing the real SCRIPE design system later: every other widget reads
/// colors through `Theme.of(context).extension<ScripeTokens>()` or through
/// `Theme.of(context).colorScheme` — never a raw hex literal. Replacing the
/// provisional constants below (and re-running the exit-gate test) is the
/// entire migration.
abstract final class AppTheme {
  // --- Relay vNext provisional brand tokens -------------------------------
  //
  // Provisional hex values carried over from the sibling SCRIPE-Frontend
  // repo's "Relay vNext" design system. Expected to be replaced wholesale
  // when the real design system is imported (spec D7).

  /// Signal Lime. A signal color (primary action / live state), not ambient
  /// decoration. On a Lime fill the foreground is always [_ink], never white.
  static const _signal = Color(0xFFC6FF00);

  /// Ink. Near-black foreground used on [_signal] fills.
  static const _ink = Color(0xFF0D0D0E);

  /// Void. Dark theme canvas (base background).
  static const _voidCanvas = Color(0xFF050506);

  /// Carbon. Dark theme raised surface.
  static const _carbon = Color(0xFF151719);

  /// Graphite. Structural border/divider color. One value covers both
  /// brightnesses — the brief only supplies a single structural hex.
  static const _graphite = Color(0xFF3F4347);

  /// Mineral Silver. Neutral/secondary content color. One value covers both
  /// brightnesses — the brief only supplies a single neutral hex.
  static const _mineralSilver = Color(0xFFD7D8D6);

  /// Light Canvas. Light theme canvas (base background).
  static const _lightCanvas = Color(0xFFF7F8F5);

  /// Light Subtle. Light theme raised surface.
  static const _lightSubtle = Color(0xFFEEF0EB);

  /// Accent Text On Light. Accent-colored text tuned for contrast when
  /// composited on a light surface (raw Signal Lime fails contrast there).
  /// Same value in both themes — its contract is "on light", not "in the
  /// light theme".
  static const _accentTextOnLight = Color(0xFF4C6200);

  /// Danger. Not specified in the Relay vNext handoff yet — provisional
  /// placeholder (a standard accessible red) pending the real design import.
  static const _danger = Color(0xFFE5484D);

  static const _radiusS = 4.0;
  static const _radiusM = 8.0;
  static const _radiusL = 16.0;

  static const _padS = EdgeInsets.all(8);
  static const _padM = EdgeInsets.all(16);
  static const _padL = EdgeInsets.all(24);

  /// Shared token base; [dark] and [light] each override [ScripeTokens.canvas]
  /// and [ScripeTokens.surfaceRaised] for their brightness.
  static const _tokens = ScripeTokens(
    signal: _signal,
    ink: _ink,
    canvas: _voidCanvas,
    surfaceRaised: _carbon,
    structural: _graphite,
    neutral: _mineralSilver,
    accentTextOnLight: _accentTextOnLight,
    danger: _danger,
    radiusS: _radiusS,
    radiusM: _radiusM,
    radiusL: _radiusL,
    padS: _padS,
    padM: _padM,
    padL: _padL,
  );

  static ThemeData dark() {
    final tokens = _tokens.copyWith(
      canvas: _voidCanvas,
      surfaceRaised: _carbon,
    );
    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: _signal,
          brightness: Brightness.dark,
        ).copyWith(
          // Signal Lime rule: on a Lime fill the foreground is always Ink.
          primary: _signal,
          onPrimary: _ink,
          surface: tokens.canvas,
          error: _danger,
          onError: Colors.white,
        );
    return _build(colorScheme, tokens);
  }

  static ThemeData light() {
    final tokens = _tokens.copyWith(
      canvas: _lightCanvas,
      surfaceRaised: _lightSubtle,
    );
    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: _signal,
          brightness: Brightness.light,
        ).copyWith(
          // Signal Lime rule: on a Lime fill the foreground is always Ink.
          primary: _signal,
          onPrimary: _ink,
          surface: tokens.canvas,
          error: _danger,
          onError: Colors.white,
        );
    return _build(colorScheme, tokens);
  }

  static ThemeData _build(ColorScheme colorScheme, ScripeTokens tokens) {
    return ThemeData(
      useMaterial3: true,
      brightness: colorScheme.brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: tokens.canvas,
      cardColor: tokens.surfaceRaised,
      dividerColor: tokens.structural,
      extensions: [tokens],
    );
  }
}
