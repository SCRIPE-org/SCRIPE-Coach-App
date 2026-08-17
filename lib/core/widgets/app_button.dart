// REDESIGN-PENDING
//
// Token-driven button. When the real design system lands, only the styling
// in [build] needs to change -- call sites (`AppButton(label: ..., onPressed:
// ...)`) stay the same.

import 'package:flutter/material.dart';

import 'package:scripe_coach/core/theme/scripe_tokens.dart';

/// The three visual weights every screen needs. There is deliberately no
/// "tertiary"/"text" variant yet -- add one only when a real screen needs it.
enum AppButtonVariant { primary, secondary, destructive }

/// Token-driven action button.
///
/// Signal Lime house rule: [AppButtonVariant.primary] fills with
/// [ScripeTokens.signal] and its foreground is always [ScripeTokens.ink],
/// never white -- see `ScripeTokens.signal`'s doc comment.
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = AppButtonVariant.primary,
  });

  final String label;
  final VoidCallback? onPressed;
  final AppButtonVariant variant;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<ScripeTokens>()!;
    final colorScheme = Theme.of(context).colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(tokens.radiusM),
    );

    return switch (variant) {
      AppButtonVariant.primary => ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: tokens.signal,
          foregroundColor: tokens.ink,
          padding: tokens.padM,
          shape: shape,
        ),
        child: Text(label),
      ),
      AppButtonVariant.secondary => OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: colorScheme.onSurface,
          side: BorderSide(color: tokens.structural),
          padding: tokens.padM,
          shape: shape,
        ),
        child: Text(label),
      ),
      AppButtonVariant.destructive => ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: tokens.danger,
          foregroundColor: colorScheme.onError,
          padding: tokens.padM,
          shape: shape,
        ),
        child: Text(label),
      ),
    };
  }
}
