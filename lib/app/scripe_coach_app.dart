import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:scripe_coach/core/auth/auth_bloc.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';
import 'package:scripe_coach/core/router/auth_redirect.dart';
import 'package:scripe_coach/core/sync/connectivity_bloc.dart';
import 'package:scripe_coach/core/theme/app_theme.dart';
import 'package:scripe_coach/features/settings/presentation/blocs/locale_bloc.dart';
import 'package:scripe_coach/features/settings/presentation/blocs/theme_bloc.dart';

/// Feeds pointer activity to the inactivity lock -- on every route except
/// [lockedPath].
///
/// ## Why the lock screen has to be excluded *here*
///
/// `InactivityService.touch()` resets **both** thresholds: the 5-minute lock
/// tier and the 15-minute forced-reauth tier. This listener sits above the
/// router's output in `MaterialApp.builder`, so without the exclusion below
/// a user tapping the lock screen would keep re-arming the escalation tier
/// indefinitely and never be forced into a full re-authentication --
/// defeating the entire second tier of design spec 9.2.
///
/// The exclusion cannot live in the lock screen itself. Flutter dispatches a
/// pointer event to **every** entry in the `HitTestResult` path and offers no
/// way to cancel that walk partway; a descendant's `AbsorbPointer` /
/// `IgnorePointer` only suppresses hit-testing within its own subtree and
/// cannot remove an ancestor `Listener` from the path. With
/// [HitTestBehavior.translucent] -- which an app-wide activity listener
/// needs, so it still sees pointers landing on empty space -- this listener
/// adds itself to the path regardless of what is below it. So the check has
/// to be made by the listener, which is what this widget does.
///
/// The route is read at pointer-down time rather than at build time, so it
/// is always the current one even when a route change did not rebuild this
/// widget.
class ActivityDetector extends StatelessWidget {
  const ActivityDetector({
    required this.router,
    required this.onActivity,
    required this.child,
    super.key,
  });

  /// Consulted (not listened to) for the current location.
  final GoRouter router;

  /// Invoked on pointer-down anywhere in [child], unless the current route
  /// is [lockedPath].
  final VoidCallback onActivity;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        if (_isOnLockScreen) return;
        onActivity();
      },
      child: child,
    );
  }

  /// `currentConfiguration.uri` is go_router's own notion of where the
  /// router currently is (it is what `GoRouter` logs as the current
  /// location), and it stays correct under `StatefulShellRoute` unlike
  /// reading a single matched sub-route.
  bool get _isOnLockScreen =>
      router.routerDelegate.currentConfiguration.uri.path == lockedPath;
}

/// The app's root widget: themes, localization, router, the bloc providers
/// every screen reads from, and the pointer hook that feeds the inactivity
/// lock.
///
/// Takes every dependency as a constructor parameter -- it never reaches
/// into the service locator. `buildApp()` in `core/di/injection.dart` is the
/// only production caller and the only place those dependencies are
/// resolved, which is what keeps this widget directly testable with fakes.
class ScripeCoachApp extends StatelessWidget {
  const ScripeCoachApp({
    required this.authBloc,
    required this.connectivityBloc,
    required this.localeBloc,
    required this.themeBloc,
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

  /// Same ownership rule as [authBloc]. Provided down the tree so
  /// `SettingsView`'s language switch can read and drive it -- this app's
  /// own `locale` field (below) is fed from the composition root's
  /// notifier, not from this bloc directly; see [locale]'s doc comment for
  /// why those are two different things.
  final LocaleBloc localeBloc;

  /// Same ownership rule as [authBloc]. Unlike [localeBloc], this app reads
  /// its state directly (`BlocBuilder`, in [build]) -- there is no
  /// non-widget-tree consumer of the theme mode the way `AuthInterceptor` is
  /// for locale, so no extra notifier seam is needed here.
  final ThemeBloc themeBloc;

  final GoRouter router;

  /// The app's current locale, as a listenable so a change rebuilds
  /// `MaterialApp.router` in place.
  ///
  /// Deliberately a `ValueListenable` rather than reading [localeBloc]'s
  /// state directly here (Task 20's forward note, honored as-is by Task 22):
  /// `AuthInterceptor` also reads the *same* underlying
  /// `ValueNotifier<Locale>` synchronously on every request
  /// (`localeTag: () => locale.value.languageCode`), entirely outside the
  /// widget tree -- a `BuildContext`-scoped `BlocBuilder` cannot serve that
  /// consumer. The composition root wires [localeBloc] to drive this same
  /// notifier (see `LocaleBloc`'s `localeNotifier` parameter), so both
  /// consumers -- this widget and `AuthInterceptor` -- stay in sync off one
  /// source of truth without either needing to know about the other.
  final ValueListenable<Locale> locale;

  /// Called on every pointer-down anywhere in the app **except** on
  /// [lockedPath] -- wired to `InactivityService.touch` by the composition
  /// root, which is what resets the idle clock behind the local lock screen.
  /// See [ActivityDetector] for why the lock screen is excluded.
  final VoidCallback onUserActivity;

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthBloc>.value(value: authBloc),
        BlocProvider<ConnectivityBloc>.value(value: connectivityBloc),
        BlocProvider<LocaleBloc>.value(value: localeBloc),
        BlocProvider<ThemeBloc>.value(value: themeBloc),
      ],
      child: ValueListenableBuilder<Locale>(
        valueListenable: locale,
        builder: (context, currentLocale, _) =>
            BlocBuilder<ThemeBloc, ThemeState>(
              bloc: themeBloc,
              builder: (context, themeState) => MaterialApp.router(
                onGenerateTitle: (context) =>
                    AppLocalizations.of(context)?.appTitle ?? 'SCRIPE Coach',
                routerConfig: router,
                theme: AppTheme.light(),
                darkTheme: AppTheme.dark(),
                themeMode: themeState.themeMode,
                locale: currentLocale,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                builder: (context, child) => ActivityDetector(
                  router: router,
                  onActivity: onUserActivity,
                  child: child ?? const SizedBox.shrink(),
                ),
              ),
            ),
      ),
    );
  }
}
