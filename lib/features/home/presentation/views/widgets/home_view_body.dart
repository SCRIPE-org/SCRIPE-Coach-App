// REDESIGN-PENDING
//
// Minimal placeholder body. Plain AppScaffold + library widgets only. The
// bottom nav (Home/Settings) chrome itself is not this screen's concern --
// it lives one level up, in `app_router.dart`'s `_HomeShell`, which wraps
// both this view and `SettingsView` in a single `StatefulShellRoute`.

import 'package:flutter/material.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';
import 'package:scripe_coach/core/sync/connectivity_bloc.dart';
import 'package:scripe_coach/core/theme/scripe_tokens.dart';
import 'package:scripe_coach/core/widgets/app_banner.dart';
import 'package:scripe_coach/core/widgets/app_scaffold.dart';

class HomeViewBody extends StatelessWidget {
  const HomeViewBody({required this.connectivityState, super.key});

  final ConnectivityState connectivityState;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).extension<ScripeTokens>()!;
    final isOffline = connectivityState is Offline;

    return AppScaffold(
      title: l10n.homeTitle,
      showBackButton: false,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isOffline) ...[
            AppBanner.offline(context),
            SizedBox(height: tokens.padM.top),
          ],
          Text(
            l10n.homeSyncStatusStub,
            style: TextStyle(color: tokens.neutral),
          ),
        ],
      ),
    );
  }
}
