// REDESIGN-PENDING
//
// Token-driven circular avatar: an image when available, initials otherwise.

import 'package:flutter/material.dart';

import 'package:scripe_coach/core/theme/scripe_tokens.dart';

class AppAvatar extends StatelessWidget {
  const AppAvatar({
    super.key,
    required this.initials,
    this.imageUrl,
    this.size = 40,
  });

  final String initials;
  final String? imageUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<ScripeTokens>()!;
    final hasImage = imageUrl != null;
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: tokens.surfaceRaised,
      backgroundImage: hasImage ? NetworkImage(imageUrl!) : null,
      child: hasImage
          ? null
          : Text(
              initials,
              style: TextStyle(
                color: tokens.neutral,
                fontSize: size * 0.4,
                fontWeight: FontWeight.w600,
              ),
            ),
    );
  }
}
