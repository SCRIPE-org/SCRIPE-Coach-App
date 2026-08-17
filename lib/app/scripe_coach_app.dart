import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:scripe_coach/core/auth/auth_bloc.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';
import 'package:scripe_coach/core/sync/connectivity_bloc.dart';
import 'package:scripe_coach/core/theme/app_theme.dart';

/// The app's root widget: themes, localization, router, the bloc providers
/// every screen reads from, and the pointer hook that feeds the inactivity
/// lock.
///
/// Takes every dependency as a constructor parameter -- it never reaches
/// into `getIt`. `bootstrap()` is the only caller and the only place the
/// service locator is read, which is what keeps this widget directly
/// testable with fakes.
class ScripeCoachApp extends StatelessWidget {
  const ScripeCoachApp({
    required this.authBloc,
    required this.connectivityBloc,
    required this.router,
    required this.locale,
    required this.onUserActivity,
    super.key,
  });

  /// Provided down the tree with `BlocProvider.value` -- the composition
  /// root owns this instance's lifecycle, so the provider must not close it.
  final AuthBloc authBloc;

  /// Same ownership rule as [authBloc].
  final ConnectivityBloc connectivityBloc;

  final GoRouter router;

  /// The app's current locale, as a listenable so a change rebuilds
  /// `MaterialApp.router` in place.
  ///
  /// Fixed at `Locale('en')` by the composition root for now. This is
  /// deliberately a `ValueListenable` rather than a plain `Locale`: Task 22
  /// introduces `LocaleBloc` and wires it into *this same parameter* by
  /// driving the notifier behind it, so nothing here has to be restructured
  /// when it lands.
  final ValueListenable<Locale> locale;

  /// Called on every pointer-down anywhere in the app -- wired to
  /// `InactivityService.touch` by the composition root, which is what resets
  /// the idle clock behind the local lock screen.
  final VoidCallback onUserActivity;

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthBloc>.value(value: authBloc),
        BlocProvider<ConnectivityBloc>.value(value: connectivityBloc),
      ],
      child: ValueListenableBuilder<Locale>(
        valueListenable: locale,
        builder: (context, currentLocale, _) => MaterialApp.router(
          onGenerateTitle: (context) =>
              AppLocalizations.of(context)?.appTitle ?? 'SCRIPE Coach',
          routerConfig: router,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          // Task 22 adds the settings-driven `ThemeBloc`; until then the
          // device preference is the honest default.
          themeMode: ThemeMode.system,
          locale: currentLocale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          // Wraps whatever the router built, so a tap anywhere in the app
          // -- on any route -- counts as activity. `translucent` so the
          // listener still sees pointers that land on empty space, and so it
          // never consumes a gesture a real widget wanted.
          builder: (context, child) => Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => onUserActivity(),
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}
