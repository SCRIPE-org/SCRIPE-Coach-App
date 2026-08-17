// REDESIGN-PENDING
//
// Token-driven in-app banner. [AppBanner.offline] is the one deliberate
// exception to "this library never owns localized strings" -- every screen
// that shows connectivity loss must say exactly the same thing, so the
// shared `offlineBanner` ARB string lives here once instead of being
// duplicated (and risking drift) at every call site. [AppSnackbar] lives in
// this file too -- it is the transient-message sibling of [AppBanner]
// (banner = persistent/dismissible, snackbar = one-shot/auto-dismissing).

import 'package:flutter/material.dart';

import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';
import 'package:scripe_coach/core/theme/scripe_tokens.dart';

enum AppBannerVariant { info, warning, danger }

class AppBanner extends StatelessWidget {
  const AppBanner({
    super.key,
    required this.message,
    this.icon,
    this.onDismiss,
    this.variant = AppBannerVariant.info,
  });

  /// The single shared "you're offline" banner -- see the file-level doc
  /// comment for why this is the one place this library reads
  /// [AppLocalizations] directly.
  factory AppBanner.offline(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AppBanner(
      message: l10n.offlineBanner,
      icon: Icons.wifi_off,
      variant: AppBannerVariant.warning,
    );
  }

  final String message;
  final IconData? icon;
  final VoidCallback? onDismiss;
  final AppBannerVariant variant;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<ScripeTokens>()!;
    final accent = switch (variant) {
      AppBannerVariant.info => tokens.signal,
      AppBannerVariant.warning => tokens.accentTextOnLight,
      AppBannerVariant.danger => tokens.danger,
    };

    return Container(
      width: double.infinity,
      padding: tokens.padM,
      decoration: BoxDecoration(
        color: tokens.surfaceRaised,
        border: Border(bottom: BorderSide(color: accent, width: 2)),
      ),
      child: Row(
        spacing: 8,
        children: [
          if (icon != null) Icon(icon, color: accent, size: 20),
          Expanded(child: Text(message)),
          if (onDismiss != null)
            IconButton(
              icon: const Icon(Icons.close, size: 18),
              color: tokens.neutral,
              onPressed: onDismiss,
            ),
        ],
      ),
    );
  }
}

/// Token-driven one-shot transient message. Static-helper class (same shape
/// as `AppDialog`) rather than a widget -- it doesn't sit in a tree, it
/// pushes onto the ambient [ScaffoldMessenger].
abstract final class AppSnackbar {
  static void show(
    BuildContext context, {
    required String message,
    AppBannerVariant variant = AppBannerVariant.info,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final tokens = Theme.of(context).extension<ScripeTokens>()!;
    final accent = switch (variant) {
      AppBannerVariant.info => tokens.signal,
      AppBannerVariant.warning => tokens.accentTextOnLight,
      AppBannerVariant.danger => tokens.danger,
    };

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: tokens.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusS),
          side: BorderSide(color: accent),
        ),
        action: (actionLabel != null && onAction != null)
            ? SnackBarAction(
                label: actionLabel,
                textColor: accent,
                onPressed: onAction,
              )
            : null,
      ),
    );
  }
}
