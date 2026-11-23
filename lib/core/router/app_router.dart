import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:scripe_coach/core/auth/auth_bloc.dart';
import 'package:scripe_coach/core/auth/auth_event.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';
import 'package:scripe_coach/core/router/auth_redirect.dart';
import 'package:scripe_coach/core/theme/scripe_tokens.dart';
import 'package:scripe_coach/core/widgets/app_banner.dart';
import 'package:scripe_coach/core/widgets/app_button.dart';
import 'package:scripe_coach/core/widgets/app_scaffold.dart';
import 'package:scripe_coach/features/auth/presentation/views/locked_view.dart';
import 'package:scripe_coach/features/auth/presentation/views/login_view.dart';
import 'package:scripe_coach/features/auth/presentation/views/splash_view.dart';
import 'package:scripe_coach/features/auth/presentation/views/two_factor_view.dart';
import 'package:scripe_coach/features/home/presentation/views/home_view.dart';
import 'package:scripe_coach/features/settings/presentation/views/settings_view.dart';

/// Builds the app's [GoRouter].
///
/// Single-authority redirect design (design spec, this task's brief):
/// there is exactly **one** top-level `redirect`, delegating entirely to
/// the pure [authRedirect] function -- no per-route `redirect`, and no
/// `onExit` anywhere in this route tree. `onExit` is deliberately avoided
/// because it has a known interaction bug with `refreshListenable`
/// (flutter/flutter#189578) that can leave the router in a broken state;
/// a single top-level redirect makes per-route `onExit` guards unnecessary
/// here anyway, since every route already re-evaluates [authRedirect] on
/// every navigation and on every [authBloc] state change.
///
/// `/locked` is intentionally outside of [authRedirect]'s mapping -- see
/// that function's doc comment. Its own guard is wired imperatively by the
/// composition root instead (`InactivityService.onLock` calling
/// `GoRouter.go(lockedPath)` directly, per Task 20) -- keeping "is this
/// session valid" and "has this valid session gone idle" as two
/// independent questions, exactly as `AuthBloc`'s and `InactivityService`'s
/// own doc comments both call for.
///
/// Every screen reaches its dependencies via `context.read<AuthBloc>()`
/// from the `BlocProvider` the composition root places above this router's
/// output -- including [SplashView], which no longer takes constructor
/// dependencies of its own (Task 21's fix round moved its offline-lease
/// check into `AuthBloc._onAppStarted` itself, closing a race between that
/// check and this router's own, correctly-immediate `Authenticated` ->
/// `/home` redirect -- see that handler's doc comment for the full story).
///
/// [appVersion] is the one screen dependency this function does have to
/// carry: it is a `package_info_plus` read the composition root performs
/// once at startup, and this router is the only thing that constructs
/// [SettingsView]. Passing it through here is what keeps that screen on
/// constructor injection instead of reaching into Infrastructure from its
/// own `build` -- see `SettingsViewBody.appVersion`.
GoRouter appRouter(AuthBloc authBloc, {String? appVersion}) {
  return GoRouter(
    initialLocation: splashPath,
    refreshListenable: _GoRouterRefreshStream(authBloc.stream),
    redirect: (context, state) =>
        authRedirect(state: authBloc.state, location: state.uri.toString()),
    routes: [
      GoRoute(
        path: splashPath,
        builder: (context, state) => const SplashView(),
      ),
      GoRoute(path: loginPath, builder: (context, state) => const LoginView()),
      GoRoute(
        path: login2faPath,
        builder: (context, state) => const TwoFactorView(),
      ),
      GoRoute(
        path: forceChangePasswordPath,
        builder: (context, state) => const _OnboardingGateTemplateView(
          isMfaEnrollment: false,
        ),
      ),
      GoRoute(
        path: mfaEnrollPath,
        builder: (context, state) => const _OnboardingGateTemplateView(
          isMfaEnrollment: true,
        ),
      ),
      GoRoute(
        path: lockedPath,
        builder: (context, state) => const LockedView(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            _HomeShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: homePath,
                builder: (context, state) => const HomeView(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: settingsPath,
                builder: (context, state) =>
                    SettingsView(appVersion: appVersion),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

// REDESIGN-PENDING
//
/// Lean template placeholder view for mandatory onboarding gates
/// (`MustChangePassword` and `RequiresMfaEnrollment`), ensuring `GoRouter`
/// always resolves an active route when `authRedirect` isolates restricted
/// onboarding sessions until product UI screens are designed.
class _OnboardingGateTemplateView extends StatelessWidget {
  const _OnboardingGateTemplateView({required this.isMfaEnrollment});

  final bool isMfaEnrollment;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).extension<ScripeTokens>()!;
    final title = isMfaEnrollment
        ? l10n.onboardingMfaEnrollTitle
        : l10n.onboardingForceChangeTitle;
    final message = isMfaEnrollment
        ? l10n.errorMfaEnrollmentRequired
        : l10n.errorMustChangePassword;
    return AppScaffold(
      title: title,
      body: Padding(
        padding: tokens.padL,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppBanner(message: message, variant: AppBannerVariant.info),
            SizedBox(height: tokens.padL.top),
            AppButton(
              label: l10n.logout,
              variant: AppButtonVariant.secondary,
              onPressed: () =>
                  context.read<AuthBloc>().add(const LogoutRequested()),
            ),
          ],
        ),
      ),
    );
  }
}

// REDESIGN-PENDING
//
// The marker is on this class rather than at the top of the file, because
// this is the only UI-bearing part of it -- the routing logic above is not a
// design-import target. The hardcoded Material `Icons.home`/`Icons.settings`
// and the stock `NavigationBar` chrome below are placeholders on the same
// footing as every other `// REDESIGN-PENDING` surface in the app.
//
/// The bottom-nav chrome shared by the Home and Settings branches -- Task
/// 22's job (splash/login/2FA/locked are wired to their real screens as of
/// Task 21). Kept private: nothing outside this file should depend on it.
///
/// A plain [Scaffold], not `AppScaffold`: [HomeView] and [SettingsView] each
/// already render their own `AppScaffold` (title bar included) for their
/// branch's content, so wrapping *that* in a second app-bar-bearing scaffold
/// here would double up the app bar. This level only ever owns the bottom
/// navigation itself.
///
/// [navigationShell] is go_router's own `StatefulNavigationShell` -- passed
/// straight through as this widget's body, and its `goBranch` is what
/// switches tabs while preserving each branch's own navigation stack (the
/// entire point of `StatefulShellRoute.indexedStack` over a plain
/// `IndexedStack`).
class _HomeShell extends StatelessWidget {
  const _HomeShell({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) => navigationShell.goBranch(
          index,
          // Reset to the branch's initial location when re-tapping the
          // already-selected tab -- the standard go_router
          // `StatefulShellRoute` idiom (matches the package's own example).
          initialLocation: index == navigationShell.currentIndex,
        ),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home),
            label: l10n.homeTitle,
          ),
          NavigationDestination(
            icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings),
            label: l10n.settingsTitle,
          ),
        ],
      ),
    );
  }
}

/// Bridges a `Bloc`'s broadcast `Stream<State>` (here, [AuthBloc]'s
/// standard `stream`) into the `Listenable` that `GoRouter`'s
/// `refreshListenable` expects -- `Bloc` does not implement `Listenable`
/// itself. This is the standard bridging pattern documented by go_router
/// for state-management libraries that expose a stream rather than a
/// `ChangeNotifier` (see the package's own Bloc-integration example);
/// go_router 17.5.0 does not ship a ready-made version of it, so it is
/// reproduced here.
///
/// Notifies once eagerly on construction (so a listener attached before
/// the first state change still sees the initial redirect evaluated), and
/// once per upstream event thereafter. [dispose] cancels the subscription
/// -- `GoRouter` owns and disposes the `Listenable` it's given, so this
/// runs when the router itself is torn down.
class _GoRouterRefreshStream extends ChangeNotifier {
  _GoRouterRefreshStream(Stream<dynamic> stream) {
    notifyListeners();
    _subscription = stream.listen((_) => notifyListeners());
  }

  late final StreamSubscription<dynamic> _subscription;

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}
