// REDESIGN-PENDING
//
// Token-driven page shell. Every screen builds on this instead of raw
// [Scaffold] so the eventual design import only has to touch this one file
// (and the widgets below), not every screen.

import 'package:flutter/material.dart';

import 'package:scripe_coach/core/theme/scripe_tokens.dart';

class AppScaffold extends StatelessWidget {
  const AppScaffold({
    super.key,
    required this.body,
    this.title,
    this.actions,
    this.floatingActionButton,
    this.bottomNavigationBar,
    this.showBackButton = true,
  });

  final Widget body;
  final String? title;
  final List<Widget>? actions;
  final Widget? floatingActionButton;
  final Widget? bottomNavigationBar;
  final bool showBackButton;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<ScripeTokens>()!;
    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: title == null
          ? null
          : AppBar(
              backgroundColor: tokens.canvas,
              elevation: 0,
              title: Text(title!),
              actions: actions,
              automaticallyImplyLeading: showBackButton,
            ),
      body: SafeArea(
        child: Padding(padding: tokens.padM, child: body),
      ),
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomNavigationBar,
    );
  }
}
