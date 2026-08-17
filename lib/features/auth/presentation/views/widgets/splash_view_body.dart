// REDESIGN-PENDING
//
// Minimal placeholder body. Plain AppScaffold + library widgets only.

import 'package:flutter/material.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';
import 'package:scripe_coach/core/theme/scripe_tokens.dart';
import 'package:scripe_coach/core/widgets/app_loading.dart';
import 'package:scripe_coach/core/widgets/app_scaffold.dart';

/// A loading indicator while `AuthBloc` settles `AppStarted` (including its
/// offline-lease check -- see `SplashView`'s doc comment) and the router's
/// redirect authority carries the user off this screen.
class SplashViewBody extends StatelessWidget {
  const SplashViewBody({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).extension<ScripeTokens>()!;

    return AppScaffold(
      showBackButton: false,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.appTitle,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            SizedBox(height: tokens.padL.top),
            const AppLoadingSpinner(),
          ],
        ),
      ),
    );
  }
}
