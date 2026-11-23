import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:scripe_coach/core/db/app_database.dart';
import 'package:scripe_coach/core/db/database_manager.dart';

/// Outbox entry status constants.
abstract final class OutboxStatus {
  static const String pending = 'pending';
  static const String syncing = 'syncing';
  static const String done = 'done';
  static const String failed = 'failed';
  static const String quarantined = 'quarantined';
}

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
    this.ownerSubject,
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

  /// Optional account subject (`sub`/`nameid`) that originated this mutation.
  final String? ownerSubject;
}

/// Reads and writes [AppDatabase]'s `OutboxEntries` table, supporting both
/// direct [AppDatabase] injection (for isolated unit tests) and dynamic
/// [DatabaseManager] resolution (so purge + re-authentication re-opens work
/// seamlessly in the same app process).
class OutboxRepository {
  OutboxRepository(AppDatabase db) : _db = db, _manager = null;

  OutboxRepository.managed(DatabaseManager manager)
    : _db = null,
      _manager = manager;

  final AppDatabase? _db;
  final DatabaseManager? _manager;

  AppDatabase? get _openDbOrNull => _db ?? _manager?.currentOrNull;

  Future<AppDatabase> _requireOpenDb() async {
    if (_db != null) return _db;
    return _manager!.ensureOpen();
  }

  /// Appends [op] to the outbox against [txn], assigning it the next
  /// monotonic `clientSequence`.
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
            createdAt: DateTime.now().toUtc(),
            ownerSubject: Value(op.ownerSubject),
          ),
        );
  }

  /// All outbox rows whose `status` is `'pending'`, ordered by
  /// `clientSequence` (FIFO).
  ///
  /// When constructed with [OutboxRepository.managed], this stream switches
  /// seamlessly across `DatabaseManager` close/re-open cycles and emits an
  /// empty list while the database is closed (after a purge, before login)
  /// without accidentally re-creating a purged database while logged out.
  Stream<List<OutboxEntry>> pending() {
    if (_db != null) {
      return _watchPending(_db);
    }

    final manager = _manager!;
    late final StreamController<List<OutboxEntry>> controller;
    StreamSubscription<AppDatabase?>? managerSub;
    StreamSubscription<List<OutboxEntry>>? dbSub;

    void bindTo(AppDatabase? db) {
      dbSub?.cancel();
      dbSub = null;
      if (db == null) {
        if (!controller.isClosed) {
          controller.add(const <OutboxEntry>[]);
        }
        return;
      }
      dbSub = _watchPending(db).listen(
        (entries) {
          if (!controller.isClosed) controller.add(entries);
        },
        onError: (Object err, StackTrace st) {
          if (!controller.isClosed) controller.addError(err, st);
        },
      );
    }

    controller = StreamController<List<OutboxEntry>>(
      onListen: () {
        bindTo(manager.currentOrNull);
        managerSub = manager.databaseChanges.listen(bindTo);
      },
      onCancel: () async {
        await dbSub?.cancel();
        await managerSub?.cancel();
      },
    );

    return controller.stream;
  }

  Stream<List<OutboxEntry>> _watchPending(AppDatabase db) {
    final query = db.select(db.outboxEntries)
      ..where((t) => t.status.equals(OutboxStatus.pending))
      ..orderBy([(t) => OrderingTerm.asc(t.clientSequence)]);
    return query.watch();
  }

  /// Marks [operationId]'s row `'done'` -- the sync worker calls this once
  /// the backend has confirmed the operation, so it is not drained again.
  Future<void> markDone(String operationId) async {
    final db = await _requireOpenDb();
    await (db.update(db.outboxEntries)
          ..where((t) => t.id.equals(operationId)))
        .write(const OutboxEntriesCompanion(status: Value(OutboxStatus.done)));
  }

  /// Increments [operationId]'s `attemptCount` by one.
  Future<void> bumpAttempt(String operationId) async {
    final db = await _requireOpenDb();
    await (db.update(
      db.outboxEntries,
    )..where((t) => t.id.equals(operationId))).write(
      OutboxEntriesCompanion.custom(
        attemptCount: db.outboxEntries.attemptCount + const Constant(1),
      ),
    );
  }

  /// Returns the count of unsynchronized entries (`pending`, `failed`, or
  /// `quarantined`) in the currently open database, or `0` if closed/purged.
  Future<int> countUnsynced() async {
    final db = _openDbOrNull;
    if (db == null) return 0;
    final rows =
        await (db.select(db.outboxEntries)..where(
              (t) => t.status.isIn(const [
                OutboxStatus.pending,
                OutboxStatus.failed,
                OutboxStatus.quarantined,
              ]),
            ))
            .get();
    return rows.length;
  }

  /// Returns the count of quarantined entries (optionally scoped to
  /// [ownerSubject] or unowned legacy entries when [ownerSubject] is passed).
  Future<int> countQuarantined({String? ownerSubject}) async {
    final db = _openDbOrNull;
    if (db == null) return 0;
    final query = db.select(db.outboxEntries)
      ..where((t) {
        final isQuarantined = t.status.equals(OutboxStatus.quarantined);
        if (ownerSubject == null) return isQuarantined;
        return isQuarantined &
            (t.ownerSubject.equals(ownerSubject) | t.ownerSubject.isNull());
      });
    return (await query.get()).length;
  }

  /// Moves all `pending` and `failed` outbox mutations into `'quarantined'`
  /// status inside a transaction so they cannot be synced while a session is
  /// revoked or lease-expired, while preserving them safely encrypted on disk.
  ///
  /// When [ownerSubject] is provided, any unowned (`null`) rows are stamped
  /// with [ownerSubject] so a different user logging in on the same device
  /// cannot accidentally claim or upload them.
  Future<int> quarantinePending({String? ownerSubject}) async {
    final db = _openDbOrNull;
    if (db == null) return 0;

    return db.transaction(() async {
      final rows =
          await (db.select(db.outboxEntries)..where(
                (t) => t.status.isIn(const [
                  OutboxStatus.pending,
                  OutboxStatus.failed,
                ]),
              ))
              .get();
      if (rows.isEmpty) return 0;

      for (final row in rows) {
        final resolvedOwner = row.ownerSubject ?? ownerSubject;
        await (db.update(
          db.outboxEntries,
        )..where((t) => t.id.equals(row.id))).write(
          OutboxEntriesCompanion(
            status: const Value(OutboxStatus.quarantined),
            ownerSubject: Value(resolvedOwner),
          ),
        );
      }
      return rows.length;
    });
  }

  /// Restores `'quarantined'` entries owned by [ownerSubject] (or legacy
  /// unowned entries if [ownerSubject] matches) back to `'pending'` so the
  /// sync worker resumes draining them FIFO after re-authentication.
  Future<int> restoreQuarantined({String? ownerSubject}) async {
    final db = _openDbOrNull;
    if (db == null) return 0;

    return db.transaction(() async {
      final rows =
          await (db.select(db.outboxEntries)..where((t) {
                final isQuarantined = t.status.equals(OutboxStatus.quarantined);
                if (ownerSubject == null) return isQuarantined;
                return isQuarantined &
                    (t.ownerSubject.equals(ownerSubject) |
                        t.ownerSubject.isNull());
              }))
              .get();
      if (rows.isEmpty) return 0;

      for (final row in rows) {
        await (db.update(
          db.outboxEntries,
        )..where((t) => t.id.equals(row.id))).write(
          OutboxEntriesCompanion(
            status: const Value(OutboxStatus.pending),
            ownerSubject: Value(row.ownerSubject ?? ownerSubject),
          ),
        );
      }
      return rows.length;
    });
  }
}
