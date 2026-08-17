import 'package:scripe_coach/core/db/app_database.dart';
import 'package:scripe_coach/core/errors/result.dart';

/// The seam between [OutboxWorker] and whatever actually talks to the
/// backend. The HTTP-backed implementation (batching `OutboxEntry`s into
/// the real sync API calls) is deferred to Phase 2D's Football Intelligence
/// work per this task's brief -- this skeleton only needs the interface and
/// a no-op stand-in ([NoopSyncService]) so [OutboxWorker] has something
/// real to drive today.
abstract class SyncService {
  /// Attempts to push [ops] to the backend, in the order given.
  ///
  /// [OutboxWorker] is the only intended caller, and it is responsible for
  /// ordering [ops] FIFO by `clientSequence` and for calling
  /// [isSessionValid] immediately beforehand -- this method itself does not
  /// re-check ordering or session validity. A [Failure] means "retry the
  /// whole batch later" from `OutboxWorker`'s point of view (see that
  /// class's backoff handling); it does not distinguish partial success,
  /// since the real HTTP implementation (2D) is expected to make each
  /// operation idempotent via its `operationId` and either the whole batch
  /// lands or none of it does from the caller's perspective.
  Future<Result<void>> pushBatch(List<OutboxEntry> ops);

  /// Whether this device's session is still valid to push mutations with.
  ///
  /// **P0 security boundary -- the project's P0 Security Stop Rule names
  /// "revoked device syncing" as a P0 in its own right:** [OutboxWorker]
  /// must call this before every push batch and hard-stop -- pushing
  /// nothing -- the moment it returns
  /// `false`. A revoked device must never be able to keep syncing queued
  /// mutations to the backend after its session has been revoked, even if
  /// it still has a local access token that looks superficially usable and
  /// even if it still has connectivity and pending outbox rows.
  Future<bool> isSessionValid();
}

/// Does nothing: reports every batch as successfully pushed and every
/// session as valid. Stands in for the real HTTP sync service until Phase
/// 2D wires one up, so [OutboxWorker] and its DI wiring (Task 20) have a
/// concrete [SyncService] to run against in the meantime.
///
/// Not suitable for anything beyond local skeleton wiring -- reporting
/// every push as a [Success] means an outbox entry gets marked `done`
/// without ever having reached a backend. Do not use this past the
/// skeleton phase.
class NoopSyncService implements SyncService {
  const NoopSyncService();

  @override
  Future<Result<void>> pushBatch(List<OutboxEntry> ops) async =>
      const Success(null);

  @override
  Future<bool> isSessionValid() async => true;
}
