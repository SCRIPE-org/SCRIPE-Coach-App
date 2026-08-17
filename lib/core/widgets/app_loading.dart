// REDESIGN-PENDING
//
// Token-driven loading placeholders: [AppLoading] is a pulsing "skeleton"
// block for content that's about to appear in place; [AppLoadingSpinner] is
// a plain circular indicator for whole-section/whole-screen waits.

import 'package:flutter/material.dart';

import 'package:scripe_coach/core/theme/scripe_tokens.dart';

/// A pulsing skeleton placeholder, sized like the content it stands in for.
class AppLoading extends StatefulWidget {
  const AppLoading({
    super.key,
    this.height = 16,
    this.width,
    this.borderRadius,
  });

  final double height;
  final double? width;
  final BorderRadius? borderRadius;

  @override
  State<AppLoading> createState() => _AppLoadingState();
}

class _AppLoadingState extends State<AppLoading>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<ScripeTokens>()!;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final color = Color.lerp(
          tokens.surfaceRaised,
          tokens.structural,
          _controller.value,
        )!;
        return Container(
          height: widget.height,
          width: widget.width,
          decoration: BoxDecoration(
            color: color,
            borderRadius:
                widget.borderRadius ?? BorderRadius.circular(tokens.radiusS),
          ),
        );
      },
    );
  }
}

/// Plain circular spinner, for full-section/full-screen loading states.
class AppLoadingSpinner extends StatelessWidget {
  const AppLoadingSpinner({super.key, this.size = 24});

  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<ScripeTokens>()!;
    return SizedBox(
      height: size,
      width: size,
      child: CircularProgressIndicator(strokeWidth: 2.5, color: tokens.signal),
    );
  }
}
