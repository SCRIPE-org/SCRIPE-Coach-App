import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/db/app_database.dart';
import 'package:scripe_coach/core/errors/result.dart';
import 'package:scripe_coach/core/sync/connectivity_bloc.dart';
import 'package:scripe_coach/core/sync/outbox_repository.dart';
import 'package:scripe_coach/core/sync/outbox_worker.dart';
import 'package:scripe_coach/core/sync/sync_service.dart';

class _RecordingSyncService implements SyncService {
  bool valid = true;
  final List<List<String>> pushedBatches = <List<String>>[];

  @override
  Future<bool> isSessionValid() async => valid;

  @override
  Future<Result<void>> pushBatch(List<OutboxEntry> ops) async {
    pushedBatches.add(ops.map((e) => e.id).toList());
    return const Success(null);
  }
}

void main() {
  late AppDatabase db;
  late OutboxRepository repository;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repository = OutboxRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'quarantinePending preserves unsynchronized coach edits across '
    'SESSION_REVOKED, keeps them excluded from OutboxWorker pending drain, '
    'isolates by ownerSubject, and resumes FIFO sync upon same-coach restore',
    () async {
      await db.transaction(() async {
        await repository.enqueueInTransaction(
          db,
          const OutboxOp(
            operationId: 'coach-a-op-1',
            entity: 'attendance',
            payload: {'player': 'p1'},
            ownerSubject: 'coach-a',
          ),
        );
        await repository.enqueueInTransaction(
          db,
          const OutboxOp(
            operationId: 'coach-a-op-2',
            entity: 'evaluation',
            payload: {'rating': 8},
            ownerSubject: 'coach-a',
          ),
        );
      });

      final quarantinedCount = await repository.quarantinePending(
        ownerSubject: 'coach-a',
      );
      expect(quarantinedCount, 2);
      expect(await repository.countQuarantined(ownerSubject: 'coach-a'), 2);
      expect(await repository.pending().first, isEmpty);

      final syncService = _RecordingSyncService();
      final connectivity = ConnectivityBloc(
        const Stream<bool>.empty(),
        initial: const Online(),
      );
      final worker = OutboxWorker(
        outboxRepository: repository,
        syncService: syncService,
        connectivityBloc: connectivity,
      );
      addTearDown(() async {
        await worker.dispose();
        await connectivity.close();
      });

      // Even while online, quarantined mutations are NOT pushed.
      await worker.drain();
      expect(syncService.pushedBatches, isEmpty);

      // A different coach signing in on this device MUST NOT restore Coach A's work.
      final restoredForOther = await repository.restoreQuarantined(
        ownerSubject: 'coach-b',
      );
      expect(restoredForOther, 0);
      expect(await repository.pending().first, isEmpty);
      expect(await repository.countQuarantined(ownerSubject: 'coach-a'), 2);

      // Coach A re-authenticates -> quarantined edits restore cleanly and sync FIFO.
      final restoredForOwner = await repository.restoreQuarantined(
        ownerSubject: 'coach-a',
      );
      expect(restoredForOwner, 2);
      expect(await repository.countQuarantined(ownerSubject: 'coach-a'), 0);

      await worker.drain();
      expect(syncService.pushedBatches, [
        ['coach-a-op-1', 'coach-a-op-2'],
      ]);
      expect(await repository.countUnsynced(), 0);
    },
  );

  test(
    'countQuarantined and restoreQuarantined fail closed for null/empty '
    'ownerSubject and never expose or replay unowned (null owner) rows',
    () async {
      await db.transaction(() async {
        await repository.enqueueInTransaction(
          db,
          const OutboxOp(
            operationId: 'unowned-op-1',
            entity: 'attendance',
            payload: {'player': 'p1'},
          ),
        );
        await repository.enqueueInTransaction(
          db,
          const OutboxOp(
            operationId: 'coach-a-op-3',
            entity: 'attendance',
            payload: {'player': 'p2'},
            ownerSubject: 'coach-a',
          ),
        );
      });

      final quarantined = await repository.quarantinePending();
      expect(quarantined, 2);

      // Fail closed on null or empty ownerSubject (never aggregates across accounts).
      expect(await repository.countQuarantined(ownerSubject: null), 0);
      expect(await repository.countQuarantined(ownerSubject: ''), 0);
      expect(await repository.restoreQuarantined(ownerSubject: null), 0);
      expect(await repository.restoreQuarantined(ownerSubject: ''), 0);

      // Coach B cannot count or restore either unowned (null) rows or Coach A rows.
      expect(await repository.countQuarantined(ownerSubject: 'coach-b'), 0);
      expect(await repository.restoreQuarantined(ownerSubject: 'coach-b'), 0);
      expect(await repository.pending().first, isEmpty);

      // Coach A sees and restores ONLY their own explicitly owned row; unowned row stays quarantined.
      expect(await repository.countQuarantined(ownerSubject: 'coach-a'), 1);
      expect(await repository.restoreQuarantined(ownerSubject: 'coach-a'), 1);
      final pendingRows = await repository.pending().first;
      expect(pendingRows.map((e) => e.id).toList(), ['coach-a-op-3']);
    },
  );
}
