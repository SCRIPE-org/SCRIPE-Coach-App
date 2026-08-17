// REDESIGN-PENDING
//
// Token-driven raised surface container, optionally tappable.

import 'package:flutter/material.dart';

import 'package:scripe_coach/core/theme/scripe_tokens.dart';

class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding, this.onTap});

  final Widget child;
  final EdgeInsets? padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<ScripeTokens>()!;
    final radius = BorderRadius.circular(tokens.radiusM);
    final content = Container(
      padding: padding ?? tokens.padM,
      decoration: BoxDecoration(
        color: tokens.surfaceRaised,
        borderRadius: radius,
        border: Border.all(color: tokens.structural),
      ),
      child: child,
    );

    if (onTap == null) {
      return content;
    }
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: InkWell(onTap: onTap, borderRadius: radius, child: content),
    );
  }
}
