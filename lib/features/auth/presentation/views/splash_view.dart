// REDESIGN-PENDING
//
// View -> BlocConsumer wrapper -> body widget file convention, same shape
// as the other auth screens. This view is stateful (unlike its siblings)
// because it owns the offline-lease check below, which is local UI state,
// not part of AuthState.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/core/auth/auth_bloc.dart';
import 'package:scripe_coach/core/auth/auth_event.dart';
import 'package:scripe_coach/core/auth/auth_state.dart';
import 'package:scripe_coach/core/db/purge_service.dart';
import 'package:scripe_coach/core/sync/offline_lease.dart';
import 'package:scripe_coach/features/auth/presentation/views/widgets/splash_view_body.dart';

/// The splash screen. Two jobs, both fire-and-forget from [initState]:
///
/// 1. Dispatch [AppStarted] to resolve whatever session is already on disk.
///    The composition root (Task 20) already dispatches this once during
///    bootstrap, before this screen ever exists, so the shell is
///    functional immediately; dispatching it again here is idempotent (a
///    pure `TokenVault` read) and keeps this screen self-sufficient if it
///    is ever reached a different way (e.g. a widget test that pumps it
///    directly, without going through `bootstrap()`).
/// 2. Check [OfflineLease.check] and, if it reports [LeaseStatus.expired],
///    crypto-shred via [PurgeService.purge] before re-dispatching
///    [AppStarted] -- design spec §8/§9.4: "offline lease expires while
///    offline -> reads refused, shred, re-bootstrap on reconnect." This is
///    the "re-bootstrap" half of that sentence; `AuthBloc` has no dedicated
///    "lease expired" event (Task 14 fixed the event set at 7 members, all
///    backend-verified), so the purge is invoked directly here rather than
///    routed through an `AuthEvent` that would misdescribe *why* it
///    happened. Re-dispatching [AppStarted] afterward is what settles
///    `AuthState` into `Unauthenticated` (the purge clears the vault
///    session too, see `PurgeService`/`TokenVault.purgeAll`), overriding
///    whatever the very first `AppStarted` (DI's) already restored before
///    this lease check had a chance to run.
///
/// A failure during the lease check/purge (e.g. `PurgeService.purge`
/// throwing) is caught and surfaced as a minimal inline error state rather
/// than crashing -- see [SplashViewBody]. This is a narrower instance of
/// the same "don't let it crash silently" concern Task 20 raised about
/// `DatabaseOpener`'s `CIPHER_MISSING` hard stop; that specific failure
/// happens earlier, inside `bootstrap()`, *before* this widget (or any
/// widget) ever mounts -- see `bootstrap.dart`'s own doc comment for why
/// the fix for that one lives there instead of here.
class SplashView extends StatefulWidget {
  const SplashView({
    required this.offlineLease,
    required this.purgeService,
    super.key,
  });

  final OfflineLease offlineLease;
  final PurgeService purgeService;

  @override
  State<SplashView> createState() => _SplashViewState();
}

class _SplashViewState extends State<SplashView> {
  Object? _leaseCheckError;

  @override
  void initState() {
    super.initState();
    context.read<AuthBloc>().add(const AppStarted());
    unawaited(_checkOfflineLease());
  }

  Future<void> _checkOfflineLease() async {
    try {
      final status = await widget.offlineLease.check(DateTime.now());
      if (status != LeaseStatus.expired) return;

      await widget.purgeService.purge();
      if (!mounted) return;
      context.read<AuthBloc>().add(const AppStarted());
    } catch (error) {
      if (!mounted) return;
      setState(() => _leaseCheckError = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<AuthBloc, AuthState>(
      listener: (context, state) {},
      builder: (context, state) => SplashViewBody(error: _leaseCheckError),
    );
  }
}
