import 'package:scripe_coach/core/db/app_database.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/errors/result.dart';
import 'package:scripe_coach/core/sync/outbox_repository.dart';

/// Template-method base for every domain mutation that must reach the
/// backend eventually but has to work offline first.
///
/// ## The property this class exists to guarantee
///
/// A mutation like "mark attendance" or "record an evaluation" has two
/// halves: the domain write itself (an insert/update against that entity's
/// own table) and queuing it for the sync worker to push to the backend
/// (an insert into `OutboxEntries` -- see [OutboxRepository]). If those two
/// writes aren't atomic, the app can be killed between them (a crash, the
/// OS reclaiming memory, the user force-quitting) and land in one of two
/// broken states: a domain row with nothing queued to ever sync it
/// (silently lost data from the backend's point of view), or an outbox
/// entry pointing at a domain write that never actually happened (the sync
/// worker ships garbage). [execute] closes that gap by running both writes
/// inside one drift `transaction()` block: if the app dies mid-write, or
/// [performDomainWrite] throws for any reason, the transaction rolls back
/// and *neither* row exists -- the operation is atomically all-or-nothing.
/// This is the correctness property the offline sync queue's trustworthi-
/// ness depends on (spec §8).
///
/// ## How to add a new mutation
///
/// Extend this class with the concrete input/output types, implement
/// [performDomainWrite] (issuing every write through the [AppDatabase]
/// handle it is given -- never through some other captured reference, see
/// that method's doc comment for why) and [buildOp] (describing what the
/// sync worker should eventually send), then call [execute]. Every future
/// domain mutation (attendance, evaluations, ...) is expected to follow
/// this shape rather than hand-rolling transaction code per feature.
abstract class MutationCommand<TIn, TOut> {
  MutationCommand({required AppDatabase this._db, required this._outbox})
    : _resolveDb = null;

  MutationCommand.managed({
    required Future<AppDatabase> Function() ensureDatabaseOpen,
    required this._outbox,
  }) : _db = null,
       _resolveDb = ensureDatabaseOpen;

  final AppDatabase? _db;
  final Future<AppDatabase> Function()? _resolveDb;
  final OutboxRepository _outbox;

  /// Performs the domain-specific write for [input] and returns whatever
  /// [execute]'s caller should see as the successful result (e.g. the
  /// inserted/updated row).
  ///
  /// Must issue every write through [txn] -- the same [AppDatabase]
  /// instance [execute] is running inside a `transaction()` block on --
  /// and never through some other captured reference to the database.
  /// Drift scopes an open transaction to the database instance via a
  /// `Zone`, not through a distinct transaction-handle object, so a write
  /// issued through a *different* `AppDatabase` reference (or a stale one
  /// captured before the transaction opened) would silently escape the
  /// transaction and break the atomicity guarantee this class exists to
  /// provide.
  Future<TOut> performDomainWrite(AppDatabase txn, TIn input);

  /// Builds the [OutboxOp] to append for this mutation. Synchronous and
  /// side-effect free -- [execute] may call it before or after
  /// [performDomainWrite] without changing behavior.
  OutboxOp buildOp(TIn input);

  /// Runs [performDomainWrite] and [OutboxRepository.enqueueInTransaction]
  /// inside one drift transaction (spec §8) and reports the outcome as a
  /// [Result] rather than throwing.
  ///
  /// An [AppException] thrown by [performDomainWrite] is returned as-is
  /// inside a [Failure], so a domain-specific error (e.g. a validation
  /// failure) keeps its real type for the caller to branch on. Anything
  /// else thrown is wrapped as an [UnknownException]. Either way, the
  /// transaction has already rolled back by the time [execute] returns --
  /// no domain row and no outbox row were left behind.
  Future<Result<TOut>> execute(TIn input) async {
    try {
      final db = _db ?? await _resolveDb!();
      final out = await db.transaction(() async {
        final result = await performDomainWrite(db, input);
        await _outbox.enqueueInTransaction(db, buildOp(input));
        return result;
      });
      return Success(out);
    } on AppException catch (error) {
      return Failure(error);
    } catch (error) {
      return Failure(UnknownException(debugMessage: error.toString()));
    }
  }
}
