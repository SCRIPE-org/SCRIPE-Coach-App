// REDESIGN-PENDING
//
// Token-driven row list item.

import 'package:flutter/material.dart';

import 'package:scripe_coach/core/theme/scripe_tokens.dart';

class AppListTile extends StatelessWidget {
  const AppListTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<ScripeTokens>()!;
    return ListTile(
      contentPadding: tokens.padS,
      leading: leading,
      title: Text(title),
      subtitle: subtitle == null
          ? null
          : Text(subtitle!, style: TextStyle(color: tokens.neutral)),
      trailing: trailing,
      onTap: onTap,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radiusS),
      ),
    );
  }
}
