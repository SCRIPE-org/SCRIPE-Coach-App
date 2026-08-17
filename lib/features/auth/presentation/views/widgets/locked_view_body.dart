// REDESIGN-PENDING
//
// Minimal placeholder body. Plain AppScaffold + library widgets only.

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/core/auth/auth_bloc.dart';
import 'package:scripe_coach/core/auth/auth_event.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';
import 'package:scripe_coach/core/theme/scripe_tokens.dart';
import 'package:scripe_coach/core/widgets/app_button.dart';
import 'package:scripe_coach/core/widgets/app_scaffold.dart';

/// This screen is Task 17's local, on-device inactivity lock
/// (`InactivityService`) reaching tier 1 (5 idle minutes) -- it is not a
/// distinct `AuthState` branch and not backend-driven; the session
/// underneath stays `Authenticated` the whole time (see `authRedirect`'s
/// doc comment: `/locked` is deliberately left alone while `Authenticated`).
///
/// There is no quick-unlock (PIN/biometric) mechanism in this skeleton, so
/// the only backend-supported way off this screen is a real re-login: the
/// button dispatches [LogoutRequested], which clears the local session and
/// lets the router's redirect authority carry the user to `/login`. This is
/// also exactly what tier 2 (15 idle minutes,
/// `InactivityService.onReauthRequired`) already does automatically --
/// this button just lets the user trigger the same outcome voluntarily,
/// before that deadline.
class LockedViewBody extends StatelessWidget {
  const LockedViewBody({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).extension<ScripeTokens>()!;

    return AppScaffold(
      title: l10n.lockedTitle,
      showBackButton: false,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock_outline, size: 48, color: tokens.neutral),
            SizedBox(height: tokens.padM.top),
            Text(
              l10n.lockedMessage,
              textAlign: TextAlign.center,
              style: TextStyle(color: tokens.neutral),
            ),
            SizedBox(height: tokens.padL.top),
            AppButton(
              label: l10n.lockedReauthButton,
              onPressed: () =>
                  context.read<AuthBloc>().add(const LogoutRequested()),
            ),
          ],
        ),
      ),
    );
  }
}
