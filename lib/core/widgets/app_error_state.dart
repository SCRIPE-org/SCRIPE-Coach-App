// REDESIGN-PENDING
//
// Token-driven "something went wrong" placeholder, with an optional retry
// action. [message] and [retryLabel] are always caller-supplied (already
// localized) -- this library never bakes English strings into a core widget.

import 'package:flutter/material.dart';

import 'package:scripe_coach/core/theme/scripe_tokens.dart';
import 'package:scripe_coach/core/widgets/app_button.dart';

class AppErrorState extends StatelessWidget {
  const AppErrorState({
    super.key,
    required this.message,
    this.onRetry,
    this.retryLabel,
  }) : assert(
         onRetry == null || retryLabel != null,
         'retryLabel is required whenever onRetry is provided -- the caller owns localization, '
         'this widget never hardcodes a "Retry" string',
       );

  final String message;
  final VoidCallback? onRetry;
  final String? retryLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<ScripeTokens>()!;
    final gap = tokens.padM.top;
    return Center(
      child: Padding(
        padding: tokens.padL,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 48, color: tokens.danger),
            SizedBox(height: gap),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: tokens.neutral),
            ),
            if (onRetry != null) ...[
              SizedBox(height: gap),
              AppButton(
                label: retryLabel!,
                onPressed: onRetry,
                variant: AppButtonVariant.secondary,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
