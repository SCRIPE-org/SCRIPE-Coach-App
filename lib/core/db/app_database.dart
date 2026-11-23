import 'package:drift/drift.dart';

part 'app_database.g.dart';

/// The local outbox: every mutation that needs to reach the backend gets
/// appended here (in the same transaction as its domain write -- see the
/// `MutationCommand` abstraction introduced in a later task) and is drained
/// FIFO by the sync worker.
///
/// [id] is the operation id (a client-generated UUID) and is the table's
/// real primary key -- it is what the backend uses for idempotency, so it
/// has to be assignable by the client rather than database-generated.
///
/// [clientSequence] is what gives the outbox a strict local ordering to
/// drain FIFO by. It is declared `unique()`, not `autoIncrement()`: drift
/// requires an `autoIncrement()` `IntColumn` to be the table's *sole*
/// primary key (see `Table.primaryKey`'s doc comment -- combining it with a
/// separate declared primary key throws at runtime), and here [id] is
/// already the primary key. The monotonically increasing value itself is
/// assigned by the writer at insert time (e.g.
/// `SELECT COALESCE(MAX(clientSequence), 0) + 1` inside the same
/// transaction as the insert), with the `unique()` constraint below as the
/// database-enforced backstop against two concurrent writers racing to the
/// same sequence number.
@DataClassName('OutboxEntry')
class OutboxEntries extends Table {
  /// Operation id -- a client-generated UUID, also the idempotency key the
  /// backend uses to de-duplicate retried syncs.
  TextColumn get id => text()();

  /// Domain entity this operation belongs to (e.g. `'booking'`).
  TextColumn get entity => text()();

  /// JSON-encoded operation payload.
  TextColumn get payload => text()();

  /// Strict local ordering for FIFO draining -- see class doc comment for
  /// why this isn't `autoIncrement()`.
  IntColumn get clientSequence => integer().unique()();

  DateTimeColumn get createdAt => dateTime()();

  /// Number of sync attempts made so far; the sync worker uses this to back
  /// off between retries.
  IntColumn get attemptCount => integer().withDefault(const Constant(0))();

  /// One of `'pending' | 'syncing' | 'done' | 'failed' | 'quarantined'`
  /// (enforced by application code, not a DB-level check constraint, to keep
  /// the schema simple to evolve). `'quarantined'` isolates unsynchronized
  /// mutations captured when a session is revoked or an offline lease expires
  /// so they are never lost nor pushed until the owning coach re-authenticates.
  TextColumn get status => text().withDefault(const Constant('pending'))();

  /// Optional account subject (`sub`/`nameid` from the coach JWT) owning
  /// this mutation, used to prevent cross-account replay when restoring
  /// quarantined offline work on a shared device.
  TextColumn get ownerSubject => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Per-entity sync cursor/watermark, used by the sync worker to know where
/// to resume pulling remote changes from.
@DataClassName('SyncState')
class SyncStates extends Table {
  /// Domain entity name (e.g. `'booking'`); the table's primary key since
  /// there is exactly one sync state per entity.
  TextColumn get entity => text()();

  /// Opaque server-provided pagination/change cursor. Null until the first
  /// successful sync for this entity.
  TextColumn get cursor => text().nullable()();

  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {entity};
}

/// SCRIPE Coach's local offline-first database.
///
/// This class only declares the schema; opening it with encryption
/// verified is [DatabaseOpener]'s job, not this class's -- keeping the two
/// separate is what makes both independently unit-testable (this class
/// against a plain in-memory executor, [DatabaseOpener] against a fake
/// cipher probe).
@DriftDatabase(tables: [OutboxEntries, SyncStates])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(outboxEntries, outboxEntries.ownerSubject);
      }
    },
  );
}
