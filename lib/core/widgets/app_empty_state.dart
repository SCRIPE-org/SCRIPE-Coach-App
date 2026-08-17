// REDESIGN-PENDING
//
// Token-driven "nothing here yet" placeholder. Takes an already-localized
// [message] and an optional already-localized [action] widget -- this
// library never owns localized strings itself (see [AppBanner.offline] for
// the one deliberate exception, where the string is shared app-wide).

import 'package:flutter/material.dart';

import 'package:scripe_coach/core/theme/scripe_tokens.dart';

class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.message,
    this.icon = Icons.inbox_outlined,
    this.action,
  });

  final String message;
  final IconData icon;
  final Widget? action;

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
            Icon(icon, size: 48, color: tokens.neutral),
            SizedBox(height: gap),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: tokens.neutral),
            ),
            if (action != null) ...[SizedBox(height: gap), action!],
          ],
        ),
      ),
    );
  }
}
