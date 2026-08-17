// REDESIGN-PENDING
//
// Token-driven modal dialogs. Static-helper class (same shape as
// `AppTheme`) rather than a widget -- callers `await` a result, they don't
// place this in a tree.

import 'package:flutter/material.dart';

import 'package:scripe_coach/core/theme/scripe_tokens.dart';
import 'package:scripe_coach/core/widgets/app_button.dart';

abstract final class AppDialog {
  /// Shows a confirm/cancel dialog. Resolves `true` if [confirmLabel] was
  /// tapped, `false` if [cancelLabel] was tapped, `null` if dismissed
  /// (barrier tap / back button) without choosing either.
  static Future<bool?> confirm(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
    required String cancelLabel,
    bool isDestructive = false,
  }) {
    final tokens = Theme.of(context).extension<ScripeTokens>()!;
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: tokens.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusL),
        ),
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(cancelLabel),
          ),
          AppButton(
            label: confirmLabel,
            variant: isDestructive
                ? AppButtonVariant.destructive
                : AppButtonVariant.primary,
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    );
  }
}
