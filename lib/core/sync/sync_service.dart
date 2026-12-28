import 'package:scripe_coach/core/db/app_database.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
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

  /// Confirm locally that every operation belongs to the active tenant and
  /// customer account. Unknown, unbound and mixed batches must return false.
  /// Never send IDs for remote lookup or infer ownership from a valid login.
  Future<bool> ownsPendingOperations(List<String> operationIds);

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

/// Placeholder registered until the real HTTP adapter is available.
///
/// It deliberately fails closed: queued mutations stay pending, and callers
/// cannot mistake the absence of a backend adapter for a successful sync.
class NoopSyncService implements SyncService {
  const NoopSyncService();

  @override
  Future<Result<void>> pushBatch(List<OutboxEntry> ops) async => const Failure(
    UnknownException(
      code: 'SYNC_NOT_CONFIGURED',
      debugMessage: 'No backend sync adapter is configured.',
    ),
  );

  @override
  Future<bool> ownsPendingOperations(List<String> operationIds) async => false;

  @override
  Future<bool> isSessionValid() async => false;
}
