import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:scripe_coach/core/auth/auth_bloc.dart';
import 'package:scripe_coach/core/router/auth_redirect.dart';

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
/// that function's doc comment. Its own guard (driven by Task 17's
/// `InactivityService`, which is a plain callback-based service with no
/// `Listenable`/`Stream` of its own) is deliberately left for the
/// composition root (Task 20) to wire, as a second, narrower redirect (or
/// an app-level `Navigator` push) layered on top of this router rather
/// than folded into [authRedirect] -- keeping "is this session valid"
/// and "has this valid session gone idle" as two independent questions,
/// exactly as `AuthBloc`'s and `InactivityService`'s own doc comments both
/// call for.
GoRouter appRouter(AuthBloc authBloc) {
  return GoRouter(
    initialLocation: splashPath,
    refreshListenable: _GoRouterRefreshStream(authBloc.stream),
    redirect: (context, state) =>
        authRedirect(state: authBloc.state, location: state.uri.toString()),
    routes: [
      GoRoute(
        path: splashPath,
        builder: (context, state) => const _PlaceholderScreen('Splash'),
      ),
      GoRoute(
        path: loginPath,
        builder: (context, state) => const _PlaceholderScreen('Login'),
      ),
      GoRoute(
        path: login2faPath,
        builder: (context, state) => const _PlaceholderScreen('Login 2FA'),
      ),
      GoRoute(
        path: lockedPath,
        builder: (context, state) => const _PlaceholderScreen('Locked'),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) => navigationShell,
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: homePath,
                builder: (context, state) => const _PlaceholderScreen('Home'),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: settingsPath,
                builder: (context, state) =>
                    const _PlaceholderScreen('Settings'),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

/// Placeholder screen body -- every real screen (splash, login, 2FA,
/// locked, home shell, settings) is Task 20/21/22's job, out of scope for
/// this router-only task. Kept private: nothing outside this file should
/// depend on it.
class _PlaceholderScreen extends StatelessWidget {
  const _PlaceholderScreen(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: Center(child: Text(label)));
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
