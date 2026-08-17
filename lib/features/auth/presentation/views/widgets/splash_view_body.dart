// REDESIGN-PENDING
//
// Minimal placeholder body. Plain AppScaffold + library widgets only.

import 'package:flutter/material.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';
import 'package:scripe_coach/core/theme/scripe_tokens.dart';
import 'package:scripe_coach/core/widgets/app_error_state.dart';
import 'package:scripe_coach/core/widgets/app_loading.dart';
import 'package:scripe_coach/core/widgets/app_scaffold.dart';

/// [error] is non-null only when [SplashView]'s offline-lease check/purge
/// itself failed -- not a full recovery flow (this is a skeleton), just a
/// legible stop instead of a silent crash. `null` is the overwhelmingly
/// common case: a loading indicator while `AuthBloc` settles and the
/// router's redirect authority carries the user off this screen.
class SplashViewBody extends StatelessWidget {
  const SplashViewBody({required this.error, super.key});

  final Object? error;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).extension<ScripeTokens>()!;

    return AppScaffold(
      showBackButton: false,
      body: Center(
        child: error != null
            ? AppErrorState(message: l10n.errorUnknown)
            : Column(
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
