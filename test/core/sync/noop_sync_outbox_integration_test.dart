import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/db/app_database.dart';
import 'package:scripe_coach/core/sync/connectivity_bloc.dart';
import 'package:scripe_coach/core/sync/outbox_repository.dart';
import 'package:scripe_coach/core/sync/outbox_worker.dart';
import 'package:scripe_coach/core/sync/sync_service.dart';

void main() {
  test('no-op sync leaves the persisted outbox row pending', () async {
    final database = AppDatabase(NativeDatabase.memory());
    final connectivityBloc = ConnectivityBloc(
      const Stream<bool>.empty(),
      initial: const Online(),
    );
    final worker = OutboxWorker(
      outboxRepository: OutboxRepository(database),
      syncService: const NoopSyncService(),
      connectivityBloc: connectivityBloc,
      currentSession: () => const Object(),
    );

    try {
      await database
          .into(database.outboxEntries)
          .insert(
            OutboxEntriesCompanion.insert(
              id: 'queued-operation',
              entity: 'booking',
              payload: '{}',
              clientSequence: 1,
              createdAt: DateTime.utc(2026, 10, 18),
            ),
          );

      await worker.drain();

      final persisted = await database
          .select(database.outboxEntries)
          .getSingle();
      expect(persisted.status, 'pending');
      expect(persisted.attemptCount, 0);
    } finally {
      await worker.dispose();
      await connectivityBloc.close();
      await database.close();
    }
  });
}
