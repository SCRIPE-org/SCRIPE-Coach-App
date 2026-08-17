// REDESIGN-PENDING
//
// Minimal, dependency-free fallback UI for when `configureDependencies`
// itself fails -- see `bootstrap.dart`'s doc comment for why this exists
// and why it cannot be `SplashView` or any other screen in the normal
// widget tree.

import 'package:flutter/material.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';

/// Shown instead of `ScripeCoachApp` when `configureDependencies` throws
/// during bootstrap -- most plausibly `DatabaseOpener`'s `CIPHER_MISSING`
/// hard stop (a deliberate refusal to run without encryption at rest), but
/// this is not classified by exception type: *any* failure to build the
/// object graph leaves the app with nothing safe to run, and the honest
/// response is the same static "can't start" message either way, not a
/// per-cause recovery flow.
///
/// Deliberately self-contained: it builds its own `MaterialApp` (with only
/// the localization delegates, no theme/router/DI) rather than depending on
/// anything `configureDependencies` would have registered -- by definition,
/// that registration is exactly what just failed. This is *not* a recovery
/// flow (no retry, no navigation) -- it exists solely so a real, launch
/// -time failure renders as a legible static message instead of a crash to
/// a blank screen (Task 20's forward note, closed by Task 21).
class BootstrapErrorView extends StatelessWidget {
  const BootstrapErrorView({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) {
          final l10n = AppLocalizations.of(context)!;
          return Scaffold(
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline, size: 48),
                      const SizedBox(height: 16),
                      Text(l10n.errorUnknown, textAlign: TextAlign.center),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
