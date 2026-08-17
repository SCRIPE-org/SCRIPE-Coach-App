import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/db/app_database.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/errors/result.dart';
import 'package:scripe_coach/core/sync/mutation_command.dart';
import 'package:scripe_coach/core/sync/outbox_repository.dart';

/// Stands in for a real domain table (e.g. `AttendanceRecords`, which
/// doesn't exist yet in this skeleton -- real domain tables land with the
/// 2D feature work this abstraction is being built ahead of). `SyncStates`
/// is the only other table [AppDatabase] currently declares, so it plays
/// the role of "the domain write" in every test below: insert into
/// `SyncStates` == "the domain write happened".
class _RecordSyncState extends MutationCommand<String, SyncState> {
  _RecordSyncState({required super.db, required super.outbox});

  @override
  Future<SyncState> performDomainWrite(AppDatabase txn, String input) async {
    await txn
        .into(txn.syncStates)
        .insert(
          SyncStatesCompanion.insert(
            entity: input,
            updatedAt: DateTime.utc(2026, 1, 1),
          ),
        );
    return (txn.select(
      txn.syncStates,
    )..where((t) => t.entity.equals(input))).getSingle();
  }

  @override
  OutboxOp buildOp(String input) => OutboxOp(
    operationId: 'op-$input',
    entity: input,
    payload: {'entity': input},
  );
}

/// Same domain write as [_RecordSyncState], but throws *after* the insert
/// has already been issued -- this is what proves [MutationCommand.execute]
/// genuinely rolls back a completed statement rather than merely skipping
/// a later one. If the insert had never run, a passing "outbox stays
/// empty" assertion would prove nothing about atomicity at all.
class _FailingRecordSyncState extends MutationCommand<String, void> {
  _FailingRecordSyncState({required super.db, required super.outbox});

  @override
  Future<void> performDomainWrite(AppDatabase txn, String input) async {
    await txn
        .into(txn.syncStates)
        .insert(
          SyncStatesCompanion.insert(
            entity: input,
            updatedAt: DateTime.utc(2026, 1, 1),
          ),
        );
    throw StateError('domain write failed after the insert was issued');
  }

  @override
  OutboxOp buildOp(String input) => OutboxOp(
    operationId: 'op-$input',
    entity: input,
    payload: {'entity': input},
  );
}

/// Throws an [AppException] subtype directly (not wrapped in some other
/// exception) -- proves [MutationCommand.execute] preserves a
/// domain-classified failure's real type instead of flattening it to
/// [UnknownException].
class _ValidationFailingCommand extends MutationCommand<String, void> {
  _ValidationFailingCommand({required super.db, required super.outbox});

  @override
  Future<void> performDomainWrite(AppDatabase txn, String input) async {
    throw const ValidationException(
      fieldErrors: {
        'name': ['required'],
      },
    );
  }

  @override
  OutboxOp buildOp(String input) =>
      OutboxOp(operationId: 'op-$input', entity: input, payload: const {});
}

void main() {
  group('MutationCommand.execute', () {
    late AppDatabase db;
    late OutboxRepository outbox;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      outbox = OutboxRepository(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('performDomainWrite throwing rolls back both the domain row and the '
        'outbox row (atomicity)', () async {
      final command = _FailingRecordSyncState(db: db, outbox: outbox);

      final result = await command.execute('booking-fail');

      expect(result, isA<Failure<void>>());

      final syncRows = await db.select(db.syncStates).get();
      expect(
        syncRows,
        isEmpty,
        reason:
            'the domain insert was issued and must have been rolled '
            'back with the rest of the transaction',
      );

      final outboxRows = await db.select(db.outboxEntries).get();
      expect(
        outboxRows,
        isEmpty,
        reason: 'the outbox append must never have been reached/committed',
      );
    });

    test('performDomainWrite throwing returns a Failure instead of throwing '
        'out of execute', () async {
      final command = _FailingRecordSyncState(db: db, outbox: outbox);

      final result = await command.execute('booking-fail-2');

      result.fold(
        onSuccess: (_) => fail('expected a Failure'),
        onFailure: (error) => expect(error, isA<UnknownException>()),
      );
    });

    test('an AppException thrown by performDomainWrite is preserved, not '
        're-wrapped', () async {
      final command = _ValidationFailingCommand(db: db, outbox: outbox);

      final result = await command.execute('coach-1');

      result.fold(
        onSuccess: (_) => fail('expected a Failure'),
        onFailure: (error) {
          expect(error, isA<ValidationException>());
          expect((error as ValidationException).fieldErrors, {
            'name': ['required'],
          });
        },
      );

      // The atomicity guarantee holds for AppException failures too.
      final syncRows = await db.select(db.syncStates).get();
      expect(syncRows, isEmpty);
      final outboxRows = await db.select(db.outboxEntries).get();
      expect(outboxRows, isEmpty);
    });

    test(
      'a successful command writes both the domain row and the outbox row',
      () async {
        final command = _RecordSyncState(db: db, outbox: outbox);

        final result = await command.execute('booking-a');

        expect(result, isA<Success<SyncState>>());
        result.fold(
          onSuccess: (value) => expect(value.entity, 'booking-a'),
          onFailure: (_) => fail('expected a Success'),
        );

        final syncRows = await db.select(db.syncStates).get();
        expect(syncRows, hasLength(1));
        expect(syncRows.single.entity, 'booking-a');

        final outboxRows = await db.select(db.outboxEntries).get();
        expect(outboxRows, hasLength(1));
        expect(outboxRows.single.id, 'op-booking-a');
        expect(outboxRows.single.entity, 'booking-a');
        expect(outboxRows.single.payload, '{"entity":"booking-a"}');
        expect(outboxRows.single.clientSequence, 1);
        expect(outboxRows.single.status, 'pending');
        expect(outboxRows.single.attemptCount, 0);
      },
    );

    test(
      'clientSequence is monotonic across multiple successful commands',
      () async {
        final command = _RecordSyncState(db: db, outbox: outbox);

        await command.execute('booking-a');
        await command.execute('booking-b');
        await command.execute('booking-c');

        final outboxRows = await (db.select(
          db.outboxEntries,
        )..orderBy([(t) => OrderingTerm.asc(t.clientSequence)])).get();

        // Sorted defensively (in case insertion order ever changes) rather
        // than relying on the DB's default row order.
        final byId = {for (final row in outboxRows) row.id: row};
        expect(byId['op-booking-a']!.clientSequence, 1);
        expect(byId['op-booking-b']!.clientSequence, 2);
        expect(byId['op-booking-c']!.clientSequence, 3);
      },
    );
  });

  group('OutboxRepository', () {
    late AppDatabase db;
    late OutboxRepository outbox;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      outbox = OutboxRepository(db);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'pending() only returns rows with status pending, FIFO ordered',
      () async {
        await db
            .into(db.outboxEntries)
            .insert(
              OutboxEntriesCompanion.insert(
                id: 'op-2',
                entity: 'booking',
                payload: '{}',
                clientSequence: 2,
                createdAt: DateTime.utc(2026, 1, 2),
              ),
            );
        await db
            .into(db.outboxEntries)
            .insert(
              OutboxEntriesCompanion.insert(
                id: 'op-1',
                entity: 'booking',
                payload: '{}',
                clientSequence: 1,
                createdAt: DateTime.utc(2026, 1, 1),
              ),
            );
        await db
            .into(db.outboxEntries)
            .insert(
              OutboxEntriesCompanion.insert(
                id: 'op-done',
                entity: 'booking',
                payload: '{}',
                clientSequence: 3,
                createdAt: DateTime.utc(2026, 1, 3),
                status: const Value('done'),
              ),
            );

        final pending = await outbox.pending().first;

        expect(pending.map((r) => r.id).toList(), ['op-1', 'op-2']);
      },
    );

    test('markDone sets status to done', () async {
      await db
          .into(db.outboxEntries)
          .insert(
            OutboxEntriesCompanion.insert(
              id: 'op-1',
              entity: 'booking',
              payload: '{}',
              clientSequence: 1,
              createdAt: DateTime.utc(2026, 1, 1),
            ),
          );

      await outbox.markDone('op-1');

      final row = await db.select(db.outboxEntries).getSingle();
      expect(row.status, 'done');
    });

    test('bumpAttempt increments attemptCount without a stale read', () async {
      await db
          .into(db.outboxEntries)
          .insert(
            OutboxEntriesCompanion.insert(
              id: 'op-1',
              entity: 'booking',
              payload: '{}',
              clientSequence: 1,
              createdAt: DateTime.utc(2026, 1, 1),
            ),
          );

      await outbox.bumpAttempt('op-1');
      await outbox.bumpAttempt('op-1');

      final row = await db.select(db.outboxEntries).getSingle();
      expect(row.attemptCount, 2);
    });
  });
}
