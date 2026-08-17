import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:scripe_coach/core/db/app_database.dart';

/// A single mutation queued for outbound sync.
///
/// Built by a [MutationCommand] subclass's `buildOp` and appended to the
/// outbox by [OutboxRepository.enqueueInTransaction] -- see that method's
/// doc comment for the atomicity guarantee this exists to support.
class OutboxOp {
  const OutboxOp({
    required this.operationId,
    required this.entity,
    required this.payload,
  });

  /// Client-generated UUID. Also becomes [OutboxEntries.id] -- the value
  /// the backend uses as its idempotency key when this operation is retried
  /// after a dropped connection or app restart.
  final String operationId;

  /// Domain entity this operation belongs to (e.g. `'booking'`), mirrors
  /// [OutboxEntries.entity].
  final String entity;

  /// The mutation's payload. JSON-encoded (via `jsonEncode`) into
  /// [OutboxEntries.payload] when persisted -- must therefore only contain
  /// values `jsonEncode` supports.
  final Map<String, dynamic> payload;
}

/// Reads and writes [AppDatabase]'s `OutboxEntries` table.
///
/// [enqueueInTransaction] is the method `MutationCommand.execute` calls
/// from inside its `db.transaction()` block -- see that class's doc
/// comment for why the domain write and this insert must land in the same
/// transaction. The other three methods ([pending], [markDone],
/// [bumpAttempt]) are the sync worker's (Task 16) read/drain side and are
/// expected to run outside of any mutation-command transaction.
class OutboxRepository {
  OutboxRepository(this._db);

  final AppDatabase _db;

  /// Appends [op] to the outbox against [txn], assigning it the next
  /// monotonic `clientSequence`.
  ///
  /// [txn] must be the same [AppDatabase] instance currently executing
  /// inside a drift `transaction()` block. Drift scopes an open
  /// transaction to the database instance itself via a `Zone`, not through
  /// a separate transaction-handle object, so any query issued through
  /// that same instance -- this insert included -- is automatically
  /// routed into the caller's transaction. `MutationCommand.execute` is
  /// the intended caller; calling this outside of a transaction still
  /// inserts a row, but loses the atomicity guarantee the method exists to
  /// support.
  ///
  /// The next `clientSequence` is computed as
  /// `COALESCE(MAX(client_sequence), 0) + 1` against [txn] itself (see
  /// `app_database.dart`'s `OutboxEntries.clientSequence` doc comment for
  /// why this column is `unique()` rather than `autoIncrement()`), so it
  /// observes any not-yet-committed rows written earlier in the same
  /// transaction. The column's database-level `unique()` constraint is the
  /// backstop against two concurrent transactions computing the same next
  /// value.
  Future<void> enqueueInTransaction(AppDatabase txn, OutboxOp op) async {
    final row = await txn
        .customSelect(
          'SELECT COALESCE(MAX(client_sequence), 0) + 1 AS next_seq '
          'FROM outbox_entries',
        )
        .getSingle();
    final nextSequence = row.read<int>('next_seq');

    await txn
        .into(txn.outboxEntries)
        .insert(
          OutboxEntriesCompanion.insert(
            id: op.operationId,
            entity: op.entity,
            payload: jsonEncode(op.payload),
            clientSequence: nextSequence,
            createdAt: DateTime.now(),
          ),
        );
  }

  /// All outbox rows whose `status` is `'pending'`, ordered by
  /// `clientSequence` (FIFO) -- the sync worker's drain query, live via
  /// drift's query-stream so newly enqueued rows appear without polling.
  Stream<List<OutboxEntry>> pending() {
    final query = _db.select(_db.outboxEntries)
      ..where((t) => t.status.equals('pending'))
      ..orderBy([(t) => OrderingTerm.asc(t.clientSequence)]);
    return query.watch();
  }

  /// Marks [operationId]'s row `'done'` -- the sync worker calls this once
  /// the backend has confirmed the operation, so it is not drained again.
  Future<void> markDone(String operationId) {
    return (_db.update(_db.outboxEntries)
          ..where((t) => t.id.equals(operationId)))
        .write(const OutboxEntriesCompanion(status: Value('done')));
  }

  /// Increments [operationId]'s `attemptCount` by one -- the sync worker
  /// calls this after a failed sync attempt, before it backs off and
  /// retries. A single `UPDATE ... SET attempt_count = attempt_count + 1`
  /// (via drift's expression builder, not a read-then-write) so a
  /// concurrent bump can't be lost to a stale read.
  Future<void> bumpAttempt(String operationId) async {
    await (_db.update(
      _db.outboxEntries,
    )..where((t) => t.id.equals(operationId))).write(
      OutboxEntriesCompanion.custom(
        attemptCount: _db.outboxEntries.attemptCount + const Constant(1),
      ),
    );
  }
}
