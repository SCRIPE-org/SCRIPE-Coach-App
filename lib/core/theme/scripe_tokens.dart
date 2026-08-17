import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// Provisional Relay vNext design tokens.
///
/// This is the single swap point for the SCRIPE Coach app's design system:
/// every widget reads colors, radii, and spacing from
/// `Theme.of(context).extension<ScripeTokens>()` rather than from raw hex
/// values. When the real design system is imported from the sibling
/// `SCRIPE-Frontend` repo, only this file (and [AppTheme]) need to change.
///
/// Field values here are provisional Relay vNext brand tokens, not final.
///
/// Signal Lime rule: [signal] is a signal color (primary action / live
/// state), not ambient decoration. On a Lime fill the foreground is always
/// [ink], never white — see how [AppTheme.dark] wires `onPrimary: ink`.
@immutable
class ScripeTokens extends ThemeExtension<ScripeTokens> {
  const ScripeTokens({
    required this.signal,
    required this.ink,
    required this.canvas,
    required this.surfaceRaised,
    required this.structural,
    required this.neutral,
    required this.accentTextOnLight,
    required this.danger,
    required this.radiusS,
    required this.radiusM,
    required this.radiusL,
    required this.padS,
    required this.padM,
    required this.padL,
  });

  /// Signal Lime — the primary action / live-state accent. Never use as an
  /// ambient/background fill; foreground on this color is always [ink].
  final Color signal;

  /// Ink — near-black, used as the foreground on [signal] fills.
  final Color ink;

  /// Canvas — the base background color for the current brightness.
  final Color canvas;

  /// Surface Raised — elevated surface color (cards, sheets) above [canvas].
  final Color surfaceRaised;

  /// Structural — borders, dividers, and other structural line color.
  final Color structural;

  /// Neutral — secondary/muted content color.
  final Color neutral;

  /// Accent Text On Light — accent-colored text tuned for contrast on light
  /// canvases (e.g. [signal]-tinted text on a light background, where raw
  /// [signal] would fail contrast).
  final Color accentTextOnLight;

  /// Danger — destructive/error state color.
  final Color danger;

  /// Small corner radius.
  final double radiusS;

  /// Medium corner radius.
  final double radiusM;

  /// Large corner radius.
  final double radiusL;

  /// Small padding.
  final EdgeInsets padS;

  /// Medium padding.
  final EdgeInsets padM;

  /// Large padding.
  final EdgeInsets padL;

  @override
  ScripeTokens copyWith({
    Color? signal,
    Color? ink,
    Color? canvas,
    Color? surfaceRaised,
    Color? structural,
    Color? neutral,
    Color? accentTextOnLight,
    Color? danger,
    double? radiusS,
    double? radiusM,
    double? radiusL,
    EdgeInsets? padS,
    EdgeInsets? padM,
    EdgeInsets? padL,
  }) {
    return ScripeTokens(
      signal: signal ?? this.signal,
      ink: ink ?? this.ink,
      canvas: canvas ?? this.canvas,
      surfaceRaised: surfaceRaised ?? this.surfaceRaised,
      structural: structural ?? this.structural,
      neutral: neutral ?? this.neutral,
      accentTextOnLight: accentTextOnLight ?? this.accentTextOnLight,
      danger: danger ?? this.danger,
      radiusS: radiusS ?? this.radiusS,
      radiusM: radiusM ?? this.radiusM,
      radiusL: radiusL ?? this.radiusL,
      padS: padS ?? this.padS,
      padM: padM ?? this.padM,
      padL: padL ?? this.padL,
    );
  }

  @override
  ScripeTokens lerp(ThemeExtension<ScripeTokens>? other, double t) {
    if (other is! ScripeTokens) {
      return this;
    }
    return ScripeTokens(
      signal: Color.lerp(signal, other.signal, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surfaceRaised: Color.lerp(surfaceRaised, other.surfaceRaised, t)!,
      structural: Color.lerp(structural, other.structural, t)!,
      neutral: Color.lerp(neutral, other.neutral, t)!,
      accentTextOnLight: Color.lerp(
        accentTextOnLight,
        other.accentTextOnLight,
        t,
      )!,
      danger: Color.lerp(danger, other.danger, t)!,
      radiusS: lerpDouble(radiusS, other.radiusS, t)!,
      radiusM: lerpDouble(radiusM, other.radiusM, t)!,
      radiusL: lerpDouble(radiusL, other.radiusL, t)!,
      padS: EdgeInsets.lerp(padS, other.padS, t)!,
      padM: EdgeInsets.lerp(padM, other.padM, t)!,
      padL: EdgeInsets.lerp(padL, other.padL, t)!,
    );
  }
}
