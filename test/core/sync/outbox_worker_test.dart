import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scripe_coach/core/db/app_database.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/errors/result.dart';
import 'package:scripe_coach/core/sync/connectivity_bloc.dart';
import 'package:scripe_coach/core/sync/outbox_repository.dart';
import 'package:scripe_coach/core/sync/outbox_worker.dart';
import 'package:scripe_coach/core/sync/sync_service.dart';

class MockOutboxRepository extends Mock implements OutboxRepository {}

class MockSyncService extends Mock implements SyncService {}

void main() {
  late MockOutboxRepository outboxRepository;
  late MockSyncService syncService;

  setUpAll(() {
    registerFallbackValue(const <OutboxEntry>[]);
    registerFallbackValue(const <String>[]);
  });

  setUp(() {
    outboxRepository = MockOutboxRepository();
    syncService = MockSyncService();
    // Every test that reaches a push stubs isSessionValid explicitly where
    // it matters; this default keeps the "online, ordering" tests from
    // needing to repeat a true-stub they don't care about asserting on.
    when(() => syncService.ownsPendingOperations(any()))
        .thenAnswer((_) async => true);
    when(() => syncService.isSessionValid()).thenAnswer((_) async => true);
    when(() => outboxRepository.markDone(any())).thenAnswer((_) async {});
    when(() => outboxRepository.bumpAttempt(any())).thenAnswer((_) async {});
  });

  OutboxEntry op(String id, int sequence) => OutboxEntry(
    id: id,
    entity: 'booking',
    payload: '{}',
    clientSequence: sequence,
    createdAt: DateTime.utc(2026, 1, 1),
    attemptCount: 0,
    status: 'pending',
  );

  ConnectivityBloc onlineBloc() =>
      ConnectivityBloc(const Stream<bool>.empty(), initial: const Online());

  ConnectivityBloc offlineBloc() =>
      ConnectivityBloc(const Stream<bool>.empty(), initial: const Offline());

  group('online, session valid', () {
    test('pushes pending ops in clientSequence order', () async {
      // Deliberately handed back out of order -- the worker, not the
      // repository stub, is responsible for the FIFO guarantee under test.
      final ops = [op('op-3', 3), op('op-1', 1), op('op-2', 2)];
      when(() => outboxRepository.pending())
          .thenAnswer((_) => Stream.value(ops));
      when(() => syncService.pushBatch(any()))
          .thenAnswer((_) async => const Success(null));

      final connectivityBloc = onlineBloc();
      final worker = OutboxWorker(
        outboxRepository: outboxRepository,
        syncService: syncService,
        connectivityBloc: connectivityBloc,
        currentSession: () => const Object(),
      );
      addTearDown(() async {
        await worker.dispose();
        await connectivityBloc.close();
      });

      await worker.drain();

      final captured = verify(() => syncService.pushBatch(captureAny()))
          .captured;
      expect(captured, hasLength(1));
      final pushed = captured.single as List<OutboxEntry>;
      expect(pushed.map((e) => e.id).toList(), ['op-1', 'op-2', 'op-3']);
    });

    test('marks every op in the batch done after a successful push', () async {
      final ops = [op('op-1', 1), op('op-2', 2)];
      when(() => outboxRepository.pending())
          .thenAnswer((_) => Stream.value(ops));
      when(() => syncService.pushBatch(any()))
          .thenAnswer((_) async => const Success(null));

      final connectivityBloc = onlineBloc();
      final worker = OutboxWorker(
        outboxRepository: outboxRepository,
        syncService: syncService,
        connectivityBloc: connectivityBloc,
        currentSession: () => const Object(),
      );
      addTearDown(() async {
        await worker.dispose();
        await connectivityBloc.close();
      });

      await worker.drain();

      verify(() => outboxRepository.markDone('op-1')).called(1);
      verify(() => outboxRepository.markDone('op-2')).called(1);
      verifyNever(() => outboxRepository.bumpAttempt(any()));
    });

    test('bumps attempt for every op in the batch after a failed push, and '
        'does not mark any of them done', () async {
      final ops = [op('op-1', 1)];
      when(() => outboxRepository.pending())
          .thenAnswer((_) => Stream.value(ops));
      when(() => syncService.pushBatch(any()))
          .thenAnswer((_) async => const Failure(NetworkException()));

      final connectivityBloc = onlineBloc();
      final worker = OutboxWorker(
        outboxRepository: outboxRepository,
        syncService: syncService,
        connectivityBloc: connectivityBloc,
        currentSession: () => const Object(),
      );
      addTearDown(() async {
        await worker.dispose();
        await connectivityBloc.close();
      });

      await worker.drain();

      verify(() => outboxRepository.bumpAttempt('op-1')).called(1);
      verifyNever(() => outboxRepository.markDone(any()));
    });

    test('does nothing when there are no pending ops', () async {
      when(() => outboxRepository.pending())
          .thenAnswer((_) => Stream.value(const []));

      final connectivityBloc = onlineBloc();
      final worker = OutboxWorker(
        outboxRepository: outboxRepository,
        syncService: syncService,
        connectivityBloc: connectivityBloc,
        currentSession: () => const Object(),
      );
      addTearDown(() async {
        await worker.dispose();
        await connectivityBloc.close();
      });

      await worker.drain();

      verifyNever(() => syncService.pushBatch(any()));
    });

    test('isSessionValid() is checked before pushBatch is called', () async {
      final ops = [op('op-1', 1)];
      when(() => outboxRepository.pending())
          .thenAnswer((_) => Stream.value(ops));
      when(() => syncService.pushBatch(any()))
          .thenAnswer((_) async => const Success(null));

      final connectivityBloc = onlineBloc();
      final worker = OutboxWorker(
        outboxRepository: outboxRepository,
        syncService: syncService,
        connectivityBloc: connectivityBloc,
        currentSession: () => const Object(),
      );
      addTearDown(() async {
        await worker.dispose();
        await connectivityBloc.close();
      });

      await worker.drain();

      verifyInOrder([
        () => syncService.isSessionValid(),
        () => syncService.pushBatch(any()),
      ]);
    });
  });

  group('unexpected exceptions (robustness, not the P0 boundary itself)', () {
    test(
      'isSessionValid() throwing does not propagate out of drain()',
      () async {
        final ops = [op('op-1', 1)];
        when(() => outboxRepository.pending())
            .thenAnswer((_) => Stream.value(ops));
        when(() => syncService.isSessionValid())
            .thenThrow(const SocketException('no route to host'));

        final connectivityBloc = onlineBloc();
        final worker = OutboxWorker(
          outboxRepository: outboxRepository,
          syncService: syncService,
          connectivityBloc: connectivityBloc,
          currentSession: () => const Object(),
        );
        addTearDown(() async {
          await worker.dispose();
          await connectivityBloc.close();
        });

        // The important assertion is simply that this does not throw --
        // await'ing a Future that rejected without a catch would fail this
        // test with the propagated exception.
        await worker.drain();

        // The P0 gate holds even under this failure mode: a thrown
        // isSessionValid() still results in zero pushBatch calls, same as
        // an isSessionValid() that resolves to false.
        verifyNever(() => syncService.pushBatch(any()));
      },
    );

    test('pushBatch() throwing does not propagate out of drain(), and does not '
        'mark the batch done or bump its attempt count', () async {
      final ops = [op('op-1', 1)];
      when(() => outboxRepository.pending())
          .thenAnswer((_) => Stream.value(ops));
      when(() => syncService.pushBatch(any()))
          .thenThrow(const SocketException('connection reset'));

      final connectivityBloc = onlineBloc();
      final worker = OutboxWorker(
        outboxRepository: outboxRepository,
        syncService: syncService,
        connectivityBloc: connectivityBloc,
        currentSession: () => const Object(),
      );
      addTearDown(() async {
        await worker.dispose();
        await connectivityBloc.close();
      });

      await worker.drain();

      verifyNever(() => outboxRepository.markDone(any()));
      verifyNever(() => outboxRepository.bumpAttempt(any()));
    });

    test('a drain that threw does not wedge the worker -- a later drain once '
        'the dependency recovers still pushes normally', () async {
      final ops = [op('op-1', 1)];
      when(() => outboxRepository.pending())
          .thenAnswer((_) => Stream.value(ops));

      final connectivityBloc = onlineBloc();
      final worker = OutboxWorker(
        outboxRepository: outboxRepository,
        syncService: syncService,
        connectivityBloc: connectivityBloc,
        currentSession: () => const Object(),
      );
      addTearDown(() async {
        await worker.dispose();
        await connectivityBloc.close();
      });

      // First drain: the dependency is unhealthy and throws.
      when(() => syncService.isSessionValid())
          .thenThrow(const SocketException('transient'));
      await worker.drain();
      verifyNever(() => syncService.pushBatch(any()));

      // Second drain: the dependency has recovered. The earlier
      // exception must not have left the worker (e.g. its `_draining`
      // guard) stuck -- this drain should behave like any other
      // successful one.
      when(() => syncService.isSessionValid()).thenAnswer((_) async => true);
      when(() => syncService.pushBatch(any()))
          .thenAnswer((_) async => const Success(null));
      await worker.drain();

      verify(() => syncService.pushBatch(any())).called(1);
      verify(() => outboxRepository.markDone('op-1')).called(1);
    });
  });

  group('offline', () {
    test('does nothing: pending, isSessionValid and pushBatch are never '
        'touched', () async {
      final connectivityBloc = offlineBloc();
      final worker = OutboxWorker(
        outboxRepository: outboxRepository,
        syncService: syncService,
        connectivityBloc: connectivityBloc,
        currentSession: () => const Object(),
      );
      addTearDown(() async {
        await worker.dispose();
        await connectivityBloc.close();
      });

      await worker.drain();

      verifyNever(() => outboxRepository.pending());
      verifyNever(() => syncService.isSessionValid());
      verifyNever(() => syncService.pushBatch(any()));
    });
  });

  group('revoked session (P0: revoked-device syncing)', () {
    test(
      'the production no-op adapter leaves queued mutations pending',
      () async {
        final ops = [op('op-1', 1)];
        when(() => outboxRepository.pending())
            .thenAnswer((_) => Stream.value(ops));

        final connectivityBloc = onlineBloc();
        final worker = OutboxWorker(
          outboxRepository: outboxRepository,
          syncService: const NoopSyncService(),
          connectivityBloc: connectivityBloc,
          currentSession: () => const Object(),
        );
        addTearDown(() async {
          await worker.dispose();
          await connectivityBloc.close();
        });

        await worker.drain();

        verify(() => outboxRepository.pending()).called(1);
        verifyNever(() => outboxRepository.markDone(any()));
        verifyNever(() => outboxRepository.bumpAttempt(any()));
      },
    );

    test('isSessionValid() == false results in zero pushBatch calls, even '
        'though pending ops exist and connectivity is online', () async {
      final ops = [op('op-1', 1), op('op-2', 2)];
      when(() => outboxRepository.pending())
          .thenAnswer((_) => Stream.value(ops));
      when(() => syncService.isSessionValid()).thenAnswer((_) async => false);

      final connectivityBloc = onlineBloc();
      final worker = OutboxWorker(
        outboxRepository: outboxRepository,
        syncService: syncService,
        connectivityBloc: connectivityBloc,
        currentSession: () => const Object(),
      );
      addTearDown(() async {
        await worker.dispose();
        await connectivityBloc.close();
      });

      await worker.drain();

      verify(() => syncService.isSessionValid()).called(1);
      verifyNever(() => syncService.pushBatch(any()));
      // Hard stop means no side effects on the outbox either -- nothing
      // was pushed, so nothing should be marked done or have its attempt
      // count bumped.
      verifyNever(() => outboxRepository.markDone(any()));
      verifyNever(() => outboxRepository.bumpAttempt(any()));
    });

    test('the false result is re-checked on every drain call, not cached from '
        'an earlier true result', () async {
      final ops = [op('op-1', 1)];
      when(() => outboxRepository.pending())
          .thenAnswer((_) => Stream.value(ops));

      final connectivityBloc = onlineBloc();
      final worker = OutboxWorker(
        outboxRepository: outboxRepository,
        syncService: syncService,
        connectivityBloc: connectivityBloc,
        currentSession: () => const Object(),
      );
      addTearDown(() async {
        await worker.dispose();
        await connectivityBloc.close();
      });

      // First drain: session valid, push succeeds. Note the ops are left
      // 'pending' by this stub (no markDone reflected back into
      // `pending()`'s stub), which is deliberate: it means the second
      // drain below sees the *same* batch again, so a bug that pushed it
      // anyway would show up as a second `pushBatch` call, not be masked
      // by an now-empty queue.
      when(() => syncService.isSessionValid()).thenAnswer((_) async => true);
      when(() => syncService.pushBatch(any()))
          .thenAnswer((_) async => const Success(null));
      await worker.drain();
      // Consumes the one matching call recorded so far -- mocktail's
      // `verify` marks matched invocations as checked, so this also
      // resets the ledger the next assertion reads.
      verify(() => syncService.pushBatch(any())).called(1);

      // Session gets revoked between drains.
      when(() => syncService.isSessionValid()).thenAnswer((_) async => false);
      await worker.drain();

      // No new pushBatch call was made on the second drain -- the only
      // call on record was already consumed by the verify above.
      verifyNever(() => syncService.pushBatch(any()));
    });

    test('a batch already fetched from the outbox is discarded, not pushed, '
        'when the session check comes back false', () async {
      // Guards against a bug where the worker reads pending() once,
      // caches the batch, and a later drain reuses that cached batch
      // without re-running the session check against it.
      final ops = [op('op-1', 1)];
      var pendingCallCount = 0;
      when(() => outboxRepository.pending()).thenAnswer((_) {
        pendingCallCount++;
        return Stream.value(ops);
      });
      when(() => syncService.isSessionValid()).thenAnswer((_) async => false);

      final connectivityBloc = onlineBloc();
      final worker = OutboxWorker(
        outboxRepository: outboxRepository,
        syncService: syncService,
        connectivityBloc: connectivityBloc,
        currentSession: () => const Object(),
      );
      addTearDown(() async {
        await worker.dispose();
        await connectivityBloc.close();
      });

      await worker.drain();
      await worker.drain();

      expect(
        pendingCallCount,
        greaterThanOrEqualTo(1),
        reason: 'sanity check that the stub was reachable at all',
      );
      verifyNever(() => syncService.pushBatch(any()));
    });
  });
}
