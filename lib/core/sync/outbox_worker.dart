import 'dart:async';

import 'package:scripe_coach/core/errors/result.dart';
import 'package:scripe_coach/core/observability/app_logger.dart';
import 'package:scripe_coach/core/sync/connectivity_bloc.dart';
import 'package:scripe_coach/core/sync/outbox_repository.dart';
import 'package:scripe_coach/core/sync/sync_service.dart';

/// Drains [OutboxRepository]'s pending queue through [SyncService], FIFO by
/// `clientSequence`, whenever [ConnectivityBloc] says the device is online.
///
/// ## Trigger: connectivity-change-driven (deliberate skeleton scope)
///
/// The brief leaves the exact trigger mechanism open. This class wires
/// exactly one automatic trigger -- a transition to [Online] on the
/// injected [ConnectivityBloc] -- because that is the signal this task
/// actually has available; it is not meant to be the final production sync
/// engine. [drain] is also exposed publicly so a caller (a "sync now"
/// pull-to-refresh, the composition root's startup sequence, or a test) can
/// trigger the same attempt on demand. A periodic timer and/or a trigger on
/// newly-enqueued outbox rows (subscribing to [OutboxRepository.pending]
/// itself rather than only reacting to connectivity) are natural follow-ups
/// once this lands, deliberately deferred rather than guessed at here.
///
/// Both triggers funnel into the same private [_drainLocked] -- there is
/// exactly one call site for [SyncService.pushBatch] in this class, and it
/// is reached only after [SyncService.isSessionValid] has been checked for
/// *that* attempt. See [_drainLocked]'s doc comment for the full ordering
/// argument.
///
/// ## P0: revoked-device syncing
///
/// [SyncService.isSessionValid] is checked on every single attempt, always
/// strictly before [SyncService.pushBatch] is called, and the result is
/// never cached across attempts -- a device whose session was revoked since
/// the last successful push must stop pushing on the very next attempt, not
/// eventually. This is the project's P0 Security Stop Rule, which lists
/// "revoked device syncing" as a P0 in its own right: a revoked device that
/// keeps syncing is a stop-the-line defect, not a robustness nit, so this
/// ordering is a correctness requirement rather than a best-effort check.
/// The catch-all in [_drainLocked] (added to close a robustness
/// gap -- see that method's doc comment) wraps this ordering; it does not
/// change it: the `try` block still runs the session check strictly before
/// the push, the catch only reacts to an unexpected throw from either call
/// (or anything else in the block), never to the *result* of a completed
/// check.
class OutboxWorker {
  // Initializing formals with private field names -- same pattern as
  // `MutationCommand`'s constructor (see that class's doc comment): Dart
  // exposes these as the underscore-stripped named parameters
  // `outboxRepository`, `syncService`, `connectivityBloc` and `currentSession`, letting
  // callers (including every test in outbox_worker_test.dart) construct
  // this with ordinary named arguments without this class needing to
  // expose the fields themselves.
  OutboxWorker({
    required this._outboxRepository,
    required this._syncService,
    required this._connectivityBloc,
    required this._currentSession,
  }) {
    _connectivitySubscription = _connectivityBloc.stream.listen((state) {
      if (state is Online) {
        unawaited(drain());
      }
    });
  }

  final OutboxRepository _outboxRepository;
  final SyncService _syncService;
  final ConnectivityBloc _connectivityBloc;
  late final StreamSubscription<ConnectivityState> _connectivitySubscription;

  /// Guards against two overlapping drain attempts (e.g. a rapid
  /// offline/online flap firing the connectivity listener twice, or a
  /// manual [drain] call landing while the connectivity-triggered one is
  /// still in flight). A drain attempt that finds another already running
  /// simply no-ops -- the still-running one already has the current
  /// snapshot of pending ops and will pick up anything newly enqueued on
  /// its *next* trigger.
  bool _draining = false;
  bool _disposed = false;

  /// A distinct identity per authenticated interval. This guards in-flight
  /// work across logout, not ownership of rows retained across app restarts.
  final Object? Function() _currentSession;

  /// Attempts one drain of the pending outbox queue. Safe to call directly
  /// (tests do; a manual "sync now" action would too) in addition to the
  /// automatic connectivity-change trigger wired in the constructor -- both
  /// paths run the exact same gated logic in [_drainLocked].
  Future<void> drain() async {
    if (_disposed || _draining) return;
    _draining = true;
    try {
      await _drainLocked();
    } finally {
      _draining = false;
    }
  }

  /// The single implementation every trigger funnels through, in this
  /// fixed order:
  ///
  /// 1. Bail out immediately if [_connectivityBloc]'s current state is not
  ///    [Online] -- offline means do nothing at all, not even read the
  ///    outbox. Also stop if the worker has no active session.
  /// 2. Read the current pending batch from [OutboxRepository.pending] and
  ///    sort it by `clientSequence` (defensively -- [OutboxRepository]
  ///    already returns FIFO order, but the FIFO contract is specified on
  ///    *this* class, so it does not rely on that upstream detail holding).
  ///    Bail out if there is nothing pending.
  ///    Require local proof of ownership of all pending operation IDs.
  /// 3. **Call [SyncService.isSessionValid] and hard-stop -- returning
  ///    before [SyncService.pushBatch] is ever reached -- the moment it is
  ///    `false`.** This is step 3 specifically because steps 1-2 are pure
  ///    local reads with no network/backend exposure; the P0 boundary is
  ///    about the one call ([pushBatch]) that actually ships queued
  ///    mutations off the device, and the check sits immediately before
  ///    that call with nothing in between that could push first and check
  ///    after.
  /// 4. Push the batch, then mark every op in it `done` on [Success] or
  ///    bump every op's attempt count on [Failure] (backoff signal for the
  ///    next attempt -- see [OutboxRepository.bumpAttempt]'s doc comment).
  ///
  /// The whole sequence runs inside a `try`/`catch`: [SyncService] is an
  /// interface, and nothing stops a real implementation (the HTTP one
  /// lands in Phase 2D) from throwing directly -- a raw `SocketException`
  /// or `DioException` instead of resolving to `Result.Failure` -- rather
  /// than honoring the documented "report failure as a value" contract.
  /// [drain] is invoked as `unawaited(drain())` from the constructor's
  /// connectivity listener, so an uncaught throw reaching that far would
  /// become an unhandled async/zone error instead of a normal rejected
  /// `Future` some caller could catch -- a production robustness gap, even
  /// though it is not itself a security issue (nothing gets pushed
  /// incorrectly; it simply fails closed). The catch logs and swallows,
  /// leaving the batch untouched (neither marked done nor bumped) so the
  /// next drain attempt -- the next connectivity transition or manual
  /// [drain] call -- tries again from a clean slate, including its own
  /// fresh [SyncService.isSessionValid] check.
  Future<void> _drainLocked() async {
    try {
      if (_connectivityBloc.state is! Online) return;

      // The device can switch accounts during the read, the validity check
      // or the push. Even signing back in as the original account starts a
      // different session. Leave abandoned batches untouched for reconciliation.
      final session = _currentSession();
      if (session == null) return;
      bool stillCurrent() =>
          !_disposed &&
          _connectivityBloc.state is Online &&
          identical(session, _currentSession());

      final ops = await _outboxRepository.pending().first;
      if (ops.isEmpty || !stillCurrent()) return;

      final batch = [...ops]
        ..sort((a, b) => a.clientSequence.compareTo(b.clientSequence));

      // A new drain can start after a different account signs in. Session
      // continuity alone cannot establish ownership of previously saved work.
      final owned = await _syncService.ownsPendingOperations(
        List<String>.unmodifiable(batch.map((entry) => entry.id)),
      );
      if (!owned || !stillCurrent()) return;

      final sessionValid = await _syncService.isSessionValid();
      if (!sessionValid || !stillCurrent()) {
        // Hard stop: revoked device. No pushBatch call, no outbox side
        // effects -- the batch is simply left pending for a future
        // attempt made after the user re-authenticates.
        return;
      }

      final result = await _syncService.pushBatch(batch);
      final pushed = result.fold(
        onSuccess: (_) => true,
        onFailure: (_) => false,
      );
      if (pushed) {
        for (final entry in batch) {
          if (!stillCurrent()) return;
          await _outboxRepository.markDone(entry.id);
        }
      } else {
        for (final entry in batch) {
          if (!stillCurrent()) return;
          await _outboxRepository.bumpAttempt(entry.id);
        }
      }
    } catch (error, stackTrace) {
      // Deliberately broad: this is the worker's outermost boundary, and
      // any exception escaping it becomes an unhandled zone error (see
      // this method's doc comment). `AppLogger` is stateless/`const` and
      // already redacts secrets and no-ops in release builds, so logging
      // here needs no injected dependency and no wiring.
      const AppLogger().error(error, stackTrace);
    }
  }

  /// Cancels the connectivity subscription. Callers that construct an
  /// [OutboxWorker] are responsible for calling this when it's no longer
  /// needed (app shutdown, or a test's `tearDown`) -- mirrors every bloc's
  /// `close()` in this codebase.
  Future<void> dispose() {
    _disposed = true;
    return _connectivitySubscription.cancel();
  }
}
