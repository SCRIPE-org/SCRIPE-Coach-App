// REDESIGN-PENDING
//
// View -> BlocConsumer wrapper -> body widget file convention, same shape
// as the other auth screens. Still a StatefulWidget (unlike its stateless
// siblings) so [initState] can dispatch AppStarted exactly once per mount
// rather than on every build.

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/core/auth/auth_bloc.dart';
import 'package:scripe_coach/core/auth/auth_event.dart';
import 'package:scripe_coach/core/auth/auth_state.dart';
import 'package:scripe_coach/features/auth/presentation/views/widgets/splash_view_body.dart';

/// The splash screen. Dispatches [AppStarted] from [initState] to resolve
/// whatever session is already on disk. The composition root (Task 20)
/// already dispatches this once during `bootstrap()`, before this screen
/// ever exists, so the shell is functional immediately; dispatching it
/// again here is idempotent and keeps this screen self-sufficient if it is
/// ever reached a different way (e.g. a widget test that pumps it
/// directly, without going through `bootstrap()`).
///
/// ## Where the offline-lease-expiry check went
///
/// An earlier version of this screen also performed the design spec
/// §8/§9.4 offline-lease check itself, independently of `AuthBloc`'s own
/// `AppStarted` handling, and purged local data directly if the lease had
/// expired. That created a real race with the router: `authRedirect`
/// (Task 19) evacuates `/splash` the instant `AuthState` resolves to
/// `Authenticated` -- correctly and immediately, that's its whole job --
/// which could unmount this screen before its independent lease check
/// finished, leaving data crypto-shredded but `AuthState` stuck on
/// `Authenticated` with nothing left to correct it (the purge call wasn't
/// racy; the `mounted`-gated correction afterward was). Task 21's fix
/// round moved the lease check into `AuthBloc._onAppStarted` itself, so
/// `Authenticated` is never emitted for a session whose lease has already
/// expired -- see that handler's doc comment for the full account. This
/// screen no longer needs (or takes) any constructor dependencies of its
/// own as a result.
class SplashView extends StatefulWidget {
  const SplashView({super.key});

  @override
  State<SplashView> createState() => _SplashViewState();
}

class _SplashViewState extends State<SplashView> {
  @override
  void initState() {
    super.initState();
    context.read<AuthBloc>().add(const AppStarted());
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<AuthBloc, AuthState>(
      listener: (context, state) {},
      builder: (context, state) => const SplashViewBody(),
    );
  }
}
