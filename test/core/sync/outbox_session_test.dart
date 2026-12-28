import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scripe_coach/core/auth/auth_bloc.dart';
import 'package:scripe_coach/core/auth/auth_event.dart';
import 'package:scripe_coach/core/auth/auth_state.dart';
import 'package:scripe_coach/core/auth/token_vault.dart';
import 'package:scripe_coach/core/db/app_database.dart';
import 'package:scripe_coach/core/db/purge_service.dart';
import 'package:scripe_coach/core/di/injection.dart' show restoreCoachSession;
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/errors/result.dart';
import 'package:scripe_coach/core/sync/connectivity_bloc.dart';
import 'package:scripe_coach/core/sync/offline_lease.dart';
import 'package:scripe_coach/core/sync/outbox_repository.dart';
import 'package:scripe_coach/core/sync/outbox_worker.dart';
import 'package:scripe_coach/core/sync/sync_service.dart';
import 'package:scripe_coach/features/auth/data/auth_api.dart';
import 'package:scripe_coach/features/auth/data/models/login_request.dart';
import 'package:scripe_coach/features/auth/data/models/login_response.dart';

class _AuthApi extends Mock implements AuthApi {}

class _Purge extends Mock implements PurgeService {}

class _Service extends Mock implements SyncService {}

class _HeldRead extends OutboxRepository {
  _HeldRead(super.db);
  final read = Completer<void>();
  final release = Completer<void>();

  @override
  Stream<List<OutboxEntry>> pending() async* {
    final rows = await super.pending().first;
    read.complete();
    await release.future;
    yield rows;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late AuthBloc auth;
  late TokenVault vault;
  late _AuthApi api;
  late _Service service;
  late ConnectivityBloc connectivity;

  setUpAll(() {
    registerFallbackValue(const LoginRequest(username: '', password: ''));
    registerFallbackValue(const <OutboxEntry>[]);
    registerFallbackValue(const <String>[]);
  });

  Future<void> signIn(String session) async {
    when(() => api.login(any())).thenAnswer(
      (_) async => LoginResponse(
        accessToken: 'access-$session',
        refreshToken: 'refresh-$session',
        accessExpiresAt: DateTime.utc(2030),
      ),
    );
    final ready = auth.stream.firstWhere((state) => state is Authenticated);
    auth.add(const LoginSubmitted(username: 'fixture', password: 'fixture'));
    await ready;
    expect((await vault.readSession())?.accessToken, 'access-$session');
  }

  Future<void> switchTo(String destination) async {
    final cleared = auth.stream.firstWhere((state) => state is Unauthenticated);
    auth.add(const LogoutRequested());
    await cleared;
    expect(await vault.readSession(), isNull);
    await signIn(destination);
  }

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    const storage = FlutterSecureStorage();
    vault = const TokenVault(storage);
    api = _AuthApi();
    when(() => api.logout(any())).thenAnswer((_) async {});
    auth = AuthBloc(
      authApi: api,
      tokenVault: vault,
      purgeService: _Purge(),
      offlineLease: OfflineLease(storage),
    );
    db = AppDatabase(NativeDatabase.memory());
    connectivity = ConnectivityBloc(
      const Stream<bool>.empty(),
      initial: const Online(),
    );
    addTearDown(() async {
      await auth.close();
      await connectivity.close();
      await db.close();
    });
    await signIn('A');
    await db.transaction(() async {
      await OutboxRepository(db).enqueueInTransaction(
        db,
        const OutboxOp(
          operationId: '00000000-0000-4000-8000-000000000001',
          entity: 'booking',
          payload: {'fixture': 'A1'},
        ),
      );
      await db
          .into(db.syncStates)
          .insert(
            SyncStatesCompanion.insert(
              entity: 'booking',
              cursor: const Value('A-cursor'),
              updatedAt: DateTime.utc(2026, 12, 26),
            ),
          );
    });
    service = _Service();
    // Test-only owner registry. Production has no authoritative owner binding.
    when(() => service.ownsPendingOperations(any())).thenAnswer((call) async {
      final ids = call.positionalArguments.single as List<String>;
      final session = await vault.readSession();
      return session?.accessToken == 'access-A' &&
          ids.isNotEmpty &&
          ids.every((id) => id == '00000000-0000-4000-8000-000000000001');
    });
    when(() => service.isSessionValid()).thenAnswer((_) async => true);
    when(() => service.pushBatch(any()))
        .thenAnswer((_) async => const Success(null));
  });

  OutboxWorker worker({OutboxRepository? repository, SyncService? adapter}) {
    final value = OutboxWorker(
      outboxRepository: repository ?? OutboxRepository(db),
      syncService: adapter ?? service,
      connectivityBloc: connectivity,
      currentSession: () => auth.syncSession,
    );
    addTearDown(value.dispose);
    return value;
  }

  Future<void> expectPreserved() async {
    final row = await db.select(db.outboxEntries).getSingle();
    expect(row.status, 'pending');
    expect(row.attemptCount, 0);
    expect(row.payload, '{"fixture":"A1"}');
    expect((await db.select(db.syncStates).getSingle()).cursor, 'A-cursor');
  }

  Future<void> coldStart() async {
    await auth.close();
    auth = AuthBloc(
      authApi: api,
      tokenVault: vault,
      purgeService: _Purge(),
      offlineLease: OfflineLease(const FlutterSecureStorage()),
    );
    expect(auth.syncSession, isNull);
    await restoreCoachSession(auth, worker());
  }

  test(
    'already-online startup drains once after restoring the lease',
    () async {
      await coldStart();
      verify(() => service.pushBatch(any())).called(1);
      expect(auth.syncSession, isNotNull);
    },
  );

  test('a signed-out startup never schedules a later login drain', () async {
    final cleared = auth.stream.firstWhere((state) => state is Unauthenticated);
    auth.add(const LogoutRequested());
    await cleared;
    await coldStart();
    await signIn('B');
    verifyNever(() => service.isSessionValid());
    await expectPreserved();
  });

  test(
    'a new drain after switching accounts cannot send unowned work',
    () async {
      await switchTo('B');
      final active = worker();
      await active.drain();
      await active.drain();
      verifyNever(() => service.pushBatch(any()));
      await expectPreserved();
    },
  );

  test(
    'mixed ownership blocks the whole batch without changing either row',
    () async {
      await db.transaction(() async {
        await OutboxRepository(db).enqueueInTransaction(
          db,
          const OutboxOp(
            operationId: 'unbound',
            entity: 'booking',
            payload: {},
          ),
        );
      });
      await worker().drain();
      verifyNever(() => service.pushBatch(any()));
      final rows = await db.select(db.outboxEntries).get();
      expect(rows, hasLength(2));
      expect(
        rows.every((row) => row.status == 'pending' && row.attemptCount == 0),
        isTrue,
      );
    },
  );

  test(
    'a late ownership result cannot authorize a different session',
    () async {
      final started = Completer<void>();
      final release = Completer<bool>();
      when(() => service.ownsPendingOperations(any())).thenAnswer((_) {
        started.complete();
        return release.future;
      });
      final drain = worker().drain();
      await started.future;
      await switchTo('B');
      release.complete(true);
      await drain;
      verifyNever(() => service.isSessionValid());
      verifyNever(() => service.pushBatch(any()));
      await expectPreserved();
    },
  );

  test('a pending read cannot cross logout and sign-in', () async {
    final held = _HeldRead(db);
    final attempt = worker(repository: held).drain();
    await held.read.future;
    await switchTo('B');
    held.release.complete();
    await attempt;
    verifyNever(() => service.pushBatch(any()));
    await expectPreserved();
  });

  test(
    'returning to the original account cannot revive a stale session check',
    () async {
      final started = Completer<void>();
      final response = Completer<bool>();
      when(() => service.isSessionValid()).thenAnswer((_) {
        started.complete();
        return response.future;
      });
      final attempt = worker().drain();
      await started.future;
      await switchTo('B');
      await switchTo('A');
      response.complete(true);
      await attempt;
      verifyNever(() => service.pushBatch(any()));
      await expectPreserved();
    },
  );

  for (final accepted in [true, false]) {
    test(
      'a delayed push result ($accepted) cannot update the next session',
      () async {
        final started = Completer<void>();
        final response = Completer<Result<void>>();
        when(() => service.pushBatch(any())).thenAnswer((_) {
          started.complete();
          return response.future;
        });
        final attempt = worker().drain();
        await started.future;
        await switchTo('B');
        response.complete(
          accepted ? const Success(null) : const Failure(NetworkException()),
        );
        await attempt;
        await expectPreserved();
      },
    );
  }

  test('same session can finish a validated batch', () async {
    await worker().drain();
    verify(() => service.pushBatch(any())).called(1);
    expect((await db.select(db.outboxEntries).getSingle()).status, 'done');
  });

  test(
    'disabled adapter leaves queued work intact through logout and re-entry',
    () async {
      final offline = worker(adapter: const NoopSyncService());
      final key = await vault.obtainDbKey();
      for (final session in ['B', 'A']) {
        await switchTo(session);
        await offline.drain();
        await offline.drain();
        expect(await vault.obtainDbKey(), key);
        await expectPreserved();
      }
    },
  );

  test('logout blocks a new drain before the server responds', () async {
    final response = Completer<void>();
    when(() => api.logout(any())).thenAnswer((_) => response.future);
    final cleared = auth.stream.firstWhere((state) => state is Unauthenticated);
    final active = worker();
    auth.add(const LogoutRequested());
    try {
      expect(auth.syncSession, isNull);
      await active.drain();
      verifyNever(() => service.isSessionValid());
      verifyNever(() => service.pushBatch(any()));
      await expectPreserved();
    } finally {
      response.complete();
      await cleared;
    }
  });

  test('revocation invalidates the pending read synchronously', () async {
    final held = _HeldRead(db);
    final attempt = worker(repository: held).drain();
    await held.read.future;
    auth.add(const SessionRevoked());
    expect(auth.syncSession, isNull);
    held.release.complete();
    await attempt;
    verifyNever(() => service.pushBatch(any()));
    await expectPreserved();
  });

  test('disposing the worker cancels its pending continuation', () async {
    final held = _HeldRead(db);
    final active = worker(repository: held);
    final attempt = active.drain();
    await held.read.future;
    await active.dispose();
    held.release.complete();
    await attempt;
    await active.drain();
    verifyNever(() => service.isSessionValid());
    verifyNever(() => service.pushBatch(any()));
    await expectPreserved();
  });
}
