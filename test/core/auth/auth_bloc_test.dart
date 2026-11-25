import 'dart:async';
import 'dart:convert';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scripe_coach/core/auth/auth_bloc.dart';
import 'package:scripe_coach/core/auth/auth_event.dart';
import 'package:scripe_coach/core/auth/auth_state.dart';
import 'package:scripe_coach/core/auth/auth_token_refresher.dart';
import 'package:scripe_coach/core/auth/safe_bloc.dart';
import 'package:scripe_coach/core/auth/token_vault.dart';
import 'package:scripe_coach/core/db/purge_service.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/sync/offline_lease.dart';
import 'package:scripe_coach/core/sync/outbox_repository.dart';
import 'package:scripe_coach/features/auth/data/auth_api.dart';
import 'package:scripe_coach/features/auth/data/models/confirm_two_factor_response.dart';
import 'package:scripe_coach/features/auth/data/models/login_request.dart';
import 'package:scripe_coach/features/auth/data/models/login_response.dart';

class MockAuthApi extends Mock implements AuthApi {}

class MockTokenVault extends Mock implements TokenVault {}

class MockPurgeService extends Mock implements PurgeService {}

class MockOfflineLease extends Mock implements OfflineLease {}

class MockOutboxRepository extends Mock implements OutboxRepository {}

class MockAuthTokenRefresher extends Mock implements AuthTokenRefresher {}

String _jwtWithClaims(Map<String, Object?> claims) {
  final header = base64Url.encode(utf8.encode('{"alg":"HS256"}'));
  final payload = base64Url.encode(utf8.encode(jsonEncode(claims)));
  return '$header.$payload.sig';
}

void main() {
  late MockAuthApi authApi;
  late MockTokenVault tokenVault;
  late MockPurgeService purgeService;
  late MockOfflineLease offlineLease;

  setUpAll(() {
    registerFallbackValue(const LoginRequest(username: '', password: ''));
    registerFallbackValue(DateTime.utc(2020));
  });

  setUp(() {
    authApi = MockAuthApi();
    tokenVault = MockTokenVault();
    purgeService = MockPurgeService();
    offlineLease = MockOfflineLease();
    // Every branch that reaches Authenticated calls this -- stub it once
    // here so individual tests only override it if they need to assert
    // the exact arguments.
    when(
      () => tokenVault.saveSession(
        accessToken: any(named: 'accessToken'),
        refreshToken: any(named: 'refreshToken'),
        accessExpiresAt: any(named: 'accessExpiresAt'),
      ),
    ).thenAnswer((_) async {});
    when(() => tokenVault.clearSession()).thenAnswer((_) async {});
    when(() => tokenVault.readLastSubject()).thenAnswer((_) async => null);
    when(() => offlineLease.renewWithDefaultHorizon(any()))
        .thenAnswer((_) async {});
    when(() => offlineLease.clear()).thenAnswer((_) async {});
    // Every AppStarted branch that finds a session also consults the
    // offline lease now (Task 21's fix round) -- default to "active" so
    // only the tests that specifically care about lease expiry need to
    // override this.
    when(() => offlineLease.check(any()))
        .thenAnswer((_) async => LeaseStatus.active);
  });

  AuthBloc buildBloc() => AuthBloc(
    authApi: authApi,
    tokenVault: tokenVault,
    purgeService: purgeService,
    offlineLease: offlineLease,
  );

  LoginResponse tokenResponse({
    bool requires2fa = false,
    String? twoFactorPendingToken,
  }) => LoginResponse(
    accessToken: requires2fa ? '' : 'fresh-access',
    refreshToken: requires2fa ? '' : 'fresh-refresh',
    accessExpiresAt: DateTime.utc(2027),
    requires2fa: requires2fa,
    twoFactorPendingToken:
        twoFactorPendingToken ?? (requires2fa ? 'pending-2fa-token' : null),
  );

  group('AppStarted', () {
    blocTest<AuthBloc, AuthState>(
      'a session already in the vault, with an active lease, resolves '
      'straight to Authenticated',
      setUp: () {
        when(() => tokenVault.readSession()).thenAnswer(
          (_) async => SessionTokens(
            accessToken: 'a',
            refreshToken: 'r',
            accessExpiresAt: DateTime.utc(2027),
          ),
        );
        when(() => offlineLease.check(any()))
            .thenAnswer((_) async => LeaseStatus.active);
      },
      build: buildBloc,
      act: (bloc) => bloc.add(const AppStarted()),
      expect: () => const [Authenticated()],
      verify: (_) {
        verifyNever(() => purgeService.purge());
      },
    );

    blocTest<AuthBloc, AuthState>(
      'no session in the vault resolves to Unauthenticated without ever '
      'consulting the offline lease -- there is nothing to check the lease '
      'against when there was no session to begin with',
      setUp: () {
        when(() => tokenVault.readSession()).thenAnswer((_) async => null);
      },
      build: buildBloc,
      act: (bloc) => bloc.add(const AppStarted()),
      expect: () => const [Unauthenticated()],
      verify: (_) {
        verifyNever(() => offlineLease.check(any()));
      },
    );

    blocTest<AuthBloc, AuthState>(
      'a session restored from the vault with an EXPIRED offline lease '
      'purges local data and resolves to Unauthenticated -- and, critically, '
      'NEVER emits Authenticated even transiently. This is the fix for the '
      'splash/router race a prior version of this flow had: because the '
      'lease is checked (and purged, if needed) inside this same async '
      'handler before the one `emit` that could produce Authenticated is '
      'ever reached, there is no widget-lifecycle window during which the '
      'router could observe -- and navigate off of -- a stale Authenticated '
      'state over data whose lease has already expired.',
      setUp: () {
        when(() => tokenVault.readSession()).thenAnswer(
          (_) async => SessionTokens(
            accessToken: 'a',
            refreshToken: 'r',
            accessExpiresAt: DateTime.utc(2027),
          ),
        );
        when(() => offlineLease.check(any()))
            .thenAnswer((_) async => LeaseStatus.expired);
        when(() => purgeService.purge()).thenAnswer((_) async => true);
      },
      build: buildBloc,
      act: (bloc) => bloc.add(const AppStarted()),
      // A single Unauthenticated emission -- not [Authenticated(),
      // Unauthenticated()]. bloc_test's `expect` asserts the exact ordered
      // sequence of every state this handler produces, so if Authenticated
      // were emitted even momentarily before being corrected, this
      // assertion would fail. It cannot pass "by accident" the way a purely
      // widget-level test racing real async gaps might.
      expect: () => const [Unauthenticated()],
      verify: (_) {
        verify(() => purgeService.purge()).called(1);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'the second AppStarted of a cold start is dropped -- an expired-lease '
      'launch crypto-shreds exactly once, not once per dispatcher',
      setUp: () {
        // Reproduces the real cold start: `configureDependencies` raises
        // AppStarted before `runApp`, then `SplashView.initState` raises it
        // again the moment the screen mounts. With an expired lease both
        // reach PurgeService.purge() -- a destructive, non-atomic sequence
        // (destroy the key, close the handle, delete the file and its
        // -wal/-shm sidecars) that is not written to survive two of itself
        // overlapping.
        when(() => tokenVault.readSession()).thenAnswer((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return SessionTokens(
            accessToken: 'a',
            refreshToken: 'r',
            accessExpiresAt: DateTime.utc(2027),
          );
        });
        when(() => offlineLease.check(any()))
            .thenAnswer((_) async => LeaseStatus.expired);
        when(() => purgeService.purge()).thenAnswer((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return true;
        });
      },
      build: buildBloc,
      act: (bloc) => bloc
        ..add(const AppStarted())
        ..add(const AppStarted()),
      wait: const Duration(milliseconds: 200),
      expect: () => const [Unauthenticated()],
      verify: (_) {
        verify(() => purgeService.purge()).called(1);
      },
    );
  });

  group('LoginSubmitted', () {
    blocTest<AuthBloc, AuthState>(
      'success with no 2FA required saves the session and lands on '
      'Authenticated',
      setUp: () {
        when(() => authApi.login(any()))
            .thenAnswer((_) async => tokenResponse());
      },
      build: buildBloc,
      act: (bloc) =>
          bloc.add(const LoginSubmitted(username: 'coach', password: 'pw')),
      expect: () => const [Authenticating(), Authenticated()],
      verify: (_) {
        verifyInOrder([
          () => offlineLease.renewWithDefaultHorizon(any()),
          () => tokenVault.saveSession(
            accessToken: 'fresh-access',
            refreshToken: 'fresh-refresh',
            accessExpiresAt: DateTime.utc(2027),
          ),
        ]);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'does not persist or authenticate a session when the offline lease '
      'cannot be persisted',
      setUp: () {
        when(() => authApi.login(any()))
            .thenAnswer((_) async => tokenResponse());
        when(() => offlineLease.renewWithDefaultHorizon(any())).thenThrow(
          const StorageException(
            code: 'storage_unavailable',
            debugMessage: 'offline lease write failed',
          ),
        );
      },
      build: buildBloc,
      act: (bloc) =>
          bloc.add(const LoginSubmitted(username: 'coach', password: 'pw')),
      expect: () => [
        const Authenticating(),
        isA<Unauthenticated>().having(
          (state) => state.error,
          'error',
          isA<StorageException>(),
        ),
      ],
      verify: (_) {
        verifyNever(
          () => tokenVault.saveSession(
            accessToken: any(named: 'accessToken'),
            refreshToken: any(named: 'refreshToken'),
            accessExpiresAt: any(named: 'accessExpiresAt'),
          ),
        );
      },
    );

    blocTest<AuthBloc, AuthState>(
      'requires2FA: true routes to Requires2FA carrying ONLY the single-use '
      'twoFactorPendingToken (zero plaintext password or username retained)',
      setUp: () {
        when(() => authApi.login(any())).thenAnswer(
          (_) async => tokenResponse(
            requires2fa: true,
            twoFactorPendingToken: 'single-use-ticket-abc',
          ),
        );
      },
      build: buildBloc,
      act: (bloc) => bloc.add(
        const LoginSubmitted(username: 'coach', password: 'super-secret-pw'),
      ),
      expect: () => [
        const Authenticating(),
        isA<Requires2FA>()
            .having(
              (s) => s.twoFactorPendingToken,
              'twoFactorPendingToken',
              'single-use-ticket-abc',
            )
            .having(
              (s) => s.props,
              'props contain no password or username',
              const ['single-use-ticket-abc', null],
            )
            .having(
              (s) => s.toString(),
              'toString never leaks plaintext password',
              isNot(contains('super-secret-pw')),
            ),
      ],
      verify: (_) {
        verifyNever(
          () => tokenVault.saveSession(
            accessToken: any(named: 'accessToken'),
            refreshToken: any(named: 'refreshToken'),
            accessExpiresAt: any(named: 'accessExpiresAt'),
          ),
        );
      },
    );

    blocTest<AuthBloc, AuthState>(
      'requires2FA: true with missing twoFactorPendingToken fails closed '
      'back to Unauthenticated with ServerException',
      setUp: () {
        when(() => authApi.login(any())).thenAnswer(
          (_) async => LoginResponse(
            accessToken: '',
            refreshToken: '',
            accessExpiresAt: DateTime.utc(2027),
            requires2fa: true,
            twoFactorPendingToken: null,
          ),
        );
      },
      build: buildBloc,
      act: (bloc) =>
          bloc.add(const LoginSubmitted(username: 'coach', password: 'pw')),
      expect: () => [
        const Authenticating(),
        isA<Unauthenticated>().having(
          (s) => s.error,
          'error',
          isA<ServerException>(),
        ),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      '401 AUTH_INVALID_CREDENTIALS lands back on Unauthenticated carrying '
      'a typed UnauthorizedException with that code',
      setUp: () {
        when(() => authApi.login(any())).thenThrow(
          const UnauthorizedException(code: 'AUTH_INVALID_CREDENTIALS'),
        );
      },
      build: buildBloc,
      act: (bloc) =>
          bloc.add(const LoginSubmitted(username: 'coach', password: 'bad')),
      expect: () => [
        const Authenticating(),
        isA<Unauthenticated>()
            .having((s) => s.error, 'error', isA<UnauthorizedException>())
            .having(
              (s) => s.error?.code,
              'error.code',
              'AUTH_INVALID_CREDENTIALS',
            ),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      '401 AUTH_ACCOUNT_LOCKED lands back on Unauthenticated with that '
      'exact code preserved',
      setUp: () {
        when(
          () => authApi.login(any()),
        ).thenThrow(const UnauthorizedException(code: 'AUTH_ACCOUNT_LOCKED'));
      },
      build: buildBloc,
      act: (bloc) =>
          bloc.add(const LoginSubmitted(username: 'coach', password: 'pw')),
      expect: () => [
        const Authenticating(),
        isA<Unauthenticated>().having(
          (s) => s.error?.code,
          'error.code',
          'AUTH_ACCOUNT_LOCKED',
        ),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      '401 AUTH_ACCOUNT_DEACTIVATED at *login time* is just a login-form '
      'error on Unauthenticated -- it must not trigger a purge, unlike the '
      'mid-session AccountDeactivated event',
      setUp: () {
        when(() => authApi.login(any())).thenThrow(
          const UnauthorizedException(code: 'AUTH_ACCOUNT_DEACTIVATED'),
        );
      },
      build: buildBloc,
      act: (bloc) =>
          bloc.add(const LoginSubmitted(username: 'coach', password: 'pw')),
      expect: () => [
        const Authenticating(),
        isA<Unauthenticated>().having(
          (s) => s.error?.code,
          'error.code',
          'AUTH_ACCOUNT_DEACTIVATED',
        ),
      ],
      verify: (_) {
        verifyNever(() => purgeService.purge());
      },
    );

    blocTest<AuthBloc, AuthState>(
      'a second LoginSubmitted fired while the first is still in flight is '
      'dropped -- AuthApi.login is called exactly once (droppable)',
      setUp: () {
        when(() => authApi.login(any())).thenAnswer((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return tokenResponse();
        });
      },
      build: buildBloc,
      act: (bloc) {
        bloc
          ..add(const LoginSubmitted(username: 'coach', password: 'pw'))
          ..add(const LoginSubmitted(username: 'coach', password: 'pw'));
      },
      // The in-flight window above is 20ms; this waits 10x that rather
      // than 1.5x. A 10ms margin is not a margin on a loaded CI runner --
      // a scheduling hiccup between the two would make bloc_test stop
      // collecting before the first flight resolved and fail on a missing
      // Authenticated, with nothing about the code at fault. Widening the
      // wait costs nothing (bloc_test returns as soon as the expectation
      // is met) and changes nothing about what is being proven: the second
      // event is dropped, so AuthApi is called exactly once.
      wait: const Duration(milliseconds: 200),
      expect: () => const [Authenticating(), Authenticated()],
      verify: (_) {
        verify(() => authApi.login(any())).called(1);
      },
    );
  });

  group('TwoFactorSubmitted', () {
    const pending = Requires2FA(twoFactorPendingToken: 'pending-2fa-token');

    blocTest<AuthBloc, AuthState>(
      'a correct code redeems twoFactorPendingToken, saves the session, and '
      'lands on Authenticated',
      setUp: () {
        when(
          () => authApi.submit2fa(
            twoFactorPendingToken: any(named: 'twoFactorPendingToken'),
            code: any(named: 'code'),
            staySignedIn: any(named: 'staySignedIn'),
          ),
        ).thenAnswer((_) async => tokenResponse());
      },
      build: buildBloc,
      seed: () => pending,
      act: (bloc) => bloc.add(const TwoFactorSubmitted(code: '123456')),
      expect: () => const [Authenticating(), Authenticated()],
      verify: (_) {
        verify(
          () => authApi.submit2fa(
            twoFactorPendingToken: 'pending-2fa-token',
            code: '123456',
          ),
        ).called(1);
      },
    );

    blocTest<AuthBloc, AuthState>(
      '422 2FA_INVALID_CODE stays on Requires2FA with the error attached '
      'instead of bouncing back to Unauthenticated -- the user can retry '
      'against the same twoFactorPendingToken',
      setUp: () {
        when(
          () => authApi.submit2fa(
            twoFactorPendingToken: any(named: 'twoFactorPendingToken'),
            code: any(named: 'code'),
            staySignedIn: any(named: 'staySignedIn'),
          ),
        ).thenThrow(
          const ValidationException(fieldErrors: {}, code: '2FA_INVALID_CODE'),
        );
      },
      build: buildBloc,
      seed: () => pending,
      act: (bloc) => bloc.add(const TwoFactorSubmitted(code: '000000')),
      expect: () => [
        const Authenticating(),
        isA<Requires2FA>()
            .having(
              (s) => s.twoFactorPendingToken,
              'twoFactorPendingToken',
              'pending-2fa-token',
            )
            .having((s) => s.error?.code, 'error.code', '2FA_INVALID_CODE'),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      '422 2FA_CODE_ALREADY_USED stays on Requires2FA with the error '
      'attached',
      setUp: () {
        when(
          () => authApi.submit2fa(
            twoFactorPendingToken: any(named: 'twoFactorPendingToken'),
            code: any(named: 'code'),
            staySignedIn: any(named: 'staySignedIn'),
          ),
        ).thenThrow(
          const ValidationException(
            fieldErrors: {},
            code: '2FA_CODE_ALREADY_USED',
          ),
        );
      },
      build: buildBloc,
      seed: () => pending,
      act: (bloc) => bloc.add(const TwoFactorSubmitted(code: '123456')),
      expect: () => [
        const Authenticating(),
        isA<Requires2FA>().having(
          (s) => s.error?.code,
          'error.code',
          '2FA_CODE_ALREADY_USED',
        ),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      '422 2FA_NOT_ENABLED stays on Requires2FA with the error attached',
      setUp: () {
        when(
          () => authApi.submit2fa(
            twoFactorPendingToken: any(named: 'twoFactorPendingToken'),
            code: any(named: 'code'),
            staySignedIn: any(named: 'staySignedIn'),
          ),
        ).thenThrow(
          const ValidationException(fieldErrors: {}, code: '2FA_NOT_ENABLED'),
        );
      },
      build: buildBloc,
      seed: () => pending,
      act: (bloc) => bloc.add(const TwoFactorSubmitted(code: '123456')),
      expect: () => [
        const Authenticating(),
        isA<Requires2FA>().having(
          (s) => s.error?.code,
          'error.code',
          '2FA_NOT_ENABLED',
        ),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      'arriving with no pending Requires2FA state (e.g. a stray/duplicate '
      'event) is a no-op -- it must not call the API or change state',
      build: buildBloc,
      seed: () => const Unauthenticated(),
      act: (bloc) => bloc.add(const TwoFactorSubmitted(code: '123456')),
      expect: () => const <AuthState>[],
      verify: (_) {
        verifyNever(
          () => authApi.submit2fa(
            twoFactorPendingToken: any(named: 'twoFactorPendingToken'),
            code: any(named: 'code'),
            staySignedIn: any(named: 'staySignedIn'),
          ),
        );
      },
    );

    blocTest<AuthBloc, AuthState>(
      'a second TwoFactorSubmitted fired while the first is still in '
      'flight is dropped -- a resent TOTP code must not double-submit and '
      'trip 2FA_CODE_ALREADY_USED against itself',
      setUp: () {
        when(
          () => authApi.submit2fa(
            twoFactorPendingToken: any(named: 'twoFactorPendingToken'),
            code: any(named: 'code'),
            staySignedIn: any(named: 'staySignedIn'),
          ),
        ).thenAnswer((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return tokenResponse();
        });
      },
      build: buildBloc,
      seed: () => pending,
      act: (bloc) {
        bloc
          ..add(const TwoFactorSubmitted(code: '123456'))
          ..add(const TwoFactorSubmitted(code: '123456'));
      },
      wait: const Duration(milliseconds: 200),
      expect: () => const [Authenticating(), Authenticated()],
      verify: (_) {
        verify(
          () => authApi.submit2fa(
            twoFactorPendingToken: any(named: 'twoFactorPendingToken'),
            code: any(named: 'code'),
            staySignedIn: any(named: 'staySignedIn'),
          ),
        ).called(1);
      },
    );
  });

  group('SessionExpired / SessionRevoked', () {
    blocTest<AuthBloc, AuthState>(
      'SessionExpired routes an authenticated session back to '
      'Unauthenticated -- token clearing already happened upstream in '
      'RefreshInterceptor, this is purely the UI-side reaction',
      build: buildBloc,
      seed: () => const Authenticated(),
      act: (bloc) => bloc.add(const SessionExpired()),
      expect: () => const [Unauthenticated()],
    );

    blocTest<AuthBloc, AuthState>(
      'SessionRevoked routes an authenticated session back to '
      'Unauthenticated the same way',
      build: buildBloc,
      seed: () => const Authenticated(),
      act: (bloc) => bloc.add(const SessionRevoked()),
      expect: () => const [Unauthenticated()],
    );
  });

  group('AccountDeactivated', () {
    blocTest<AuthBloc, AuthState>(
      'crypto-shreds local data via PurgeService before landing on '
      'Unauthenticated',
      setUp: () {
        when(() => purgeService.purge()).thenAnswer((_) async => true);
      },
      build: buildBloc,
      seed: () => const Authenticated(),
      act: (bloc) => bloc.add(const AccountDeactivated()),
      expect: () => const [Unauthenticated()],
      verify: (_) {
        verify(() => purgeService.purge()).called(1);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'a burst of AccountDeactivated events collapses into ONE purge '
      '(droppable) -- RefreshInterceptor raises this per failing request, '
      'so a burst of concurrent 401s from a switched-off account produces a '
      'burst of identical events',
      setUp: () {
        when(() => purgeService.purge()).thenAnswer((_) async {
          // A real purge is a multi-step filesystem + secure-storage
          // sequence, not an instant one -- without a suspension point here
          // the events would serialize themselves and the test would pass
          // even with no transformer at all.
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return true;
        });
      },
      build: buildBloc,
      seed: () => const Authenticated(),
      act: (bloc) {
        bloc
          ..add(const AccountDeactivated())
          ..add(const AccountDeactivated())
          ..add(const AccountDeactivated());
      },
      wait: const Duration(milliseconds: 200),
      expect: () => const [Unauthenticated()],
      verify: (_) {
        verify(() => purgeService.purge()).called(1);
      },
    );
  });

  group('LogoutRequested', () {
    blocTest<AuthBloc, AuthState>(
      'revokes the refresh token server-side, clears the local session, '
      'and lands on Unauthenticated',
      setUp: () {
        when(() => tokenVault.readSession()).thenAnswer(
          (_) async => SessionTokens(
            accessToken: 'a',
            refreshToken: 'session-refresh',
            accessExpiresAt: DateTime.utc(2027),
          ),
        );
        when(() => authApi.logout(any())).thenAnswer((_) async {});
      },
      build: buildBloc,
      seed: () => const Authenticated(),
      act: (bloc) => bloc.add(const LogoutRequested()),
      expect: () => const [Unauthenticated()],
      verify: (_) {
        verify(() => authApi.logout('session-refresh')).called(1);
        verify(() => tokenVault.clearSession()).called(1);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'still logs out locally even if the server-side revoke call fails -- '
      'a network blip must not trap the user in an authenticated-looking '
      'state on their own device',
      setUp: () {
        when(() => tokenVault.readSession()).thenAnswer(
          (_) async => SessionTokens(
            accessToken: 'a',
            refreshToken: 'session-refresh',
            accessExpiresAt: DateTime.utc(2027),
          ),
        );
        when(() => authApi.logout(any())).thenThrow(const NetworkException());
      },
      build: buildBloc,
      seed: () => const Authenticated(),
      act: (bloc) => bloc.add(const LogoutRequested()),
      expect: () => const [Unauthenticated()],
      verify: (_) {
        verify(() => tokenVault.clearSession()).called(1);
      },
    );
  });

  group('SafeBloc', () {
    test('emit() is a silent no-op after close() instead of throwing '
        'StateError -- an in-flight handler continuation racing a disposed '
        'bloc must not crash the app', () async {
      final bloc = _CounterBloc();
      await bloc.close();

      expect(() => bloc.forceEmit(99), returnsNormally);
      expect(bloc.state, 0);
    });

    test('for comparison: a plain Bloc (not SafeBloc) really does throw a '
        'StateError from the same call after close -- confirms the guard '
        'above is doing real work, not passing by coincidence', () async {
      final bloc = _UnguardedCounterBloc();
      await bloc.close();

      expect(() => bloc.forceEmit(99), throwsStateError);
    });

    test('AuthBloc itself does not throw if the login response arrives after '
        'the bloc has already been closed', () async {
      final completer = Completer<LoginResponse>();
      when(() => authApi.login(any())).thenAnswer((_) => completer.future);
      final bloc = buildBloc();

      bloc.add(const LoginSubmitted(username: 'coach', password: 'pw'));
      await Future<void>.delayed(Duration.zero);
      await bloc.close();

      completer.complete(tokenResponse());
      await Future<void>.delayed(Duration.zero);
      // Reaching here without an unhandled exception is the assertion.
    });
  });

  group('Offline quarantine & database re-open on SessionRevoked / LeaseExpired', () {
    late MockOutboxRepository outboxRepository;
    late int ensureDbOpenCalls;
    late int sessionRestoredCalls;

    setUp(() {
      outboxRepository = MockOutboxRepository();
      ensureDbOpenCalls = 0;
      sessionRestoredCalls = 0;
      when(() => tokenVault.readLastSubject())
          .thenAnswer((_) async => 'coach-1');
      when(() => purgeService.purge()).thenAnswer((_) async => true);
      when(() => outboxRepository.countUnsynced()).thenAnswer((_) async => 0);
      when(
        () => outboxRepository.countQuarantined(
          ownerSubject: any(named: 'ownerSubject'),
        ),
      ).thenAnswer((_) async => 0);
      when(
        () => outboxRepository.quarantinePending(
          ownerSubject: any(named: 'ownerSubject'),
        ),
      ).thenAnswer((_) async => 0);
      when(
        () => outboxRepository.restoreQuarantined(
          ownerSubject: any(named: 'ownerSubject'),
        ),
      ).thenAnswer((_) async => 0);
    });

    AuthBloc buildHardenedBloc() => AuthBloc(
      authApi: authApi,
      tokenVault: tokenVault,
      purgeService: purgeService,
      offlineLease: offlineLease,
      outboxRepository: outboxRepository,
      ensureDatabaseOpen: () async => ensureDbOpenCalls++,
      onSessionRestored: () => sessionRestoredCalls++,
    );

    blocTest<AuthBloc, AuthState>(
      'SessionRevoked quarantines unsynchronized outbox edits instead of purging '
      'them and emits Unauthenticated with quarantinedCount & SESSION_REVOKED',
      setUp: () {
        when(() => outboxRepository.quarantinePending(ownerSubject: 'coach-1'))
            .thenAnswer((_) async => 3);
      },
      build: buildHardenedBloc,
      seed: () => const Authenticated(),
      act: (bloc) => bloc.add(const SessionRevoked()),
      expect: () => [
        isA<Unauthenticated>()
            .having((s) => s.quarantinedCount, 'quarantinedCount', 3)
            .having((s) => s.error?.code, 'error.code', 'SESSION_REVOKED'),
      ],
      verify: (_) {
        verifyNever(() => purgeService.purge());
        verify(
          () => outboxRepository.quarantinePending(ownerSubject: 'coach-1'),
        ).called(1);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'AppStarted with an expired offline lease and unsynced work quarantines '
      'pending edits and clears only session tokens (no destructive purge)',
      setUp: () {
        when(() => tokenVault.readSession()).thenAnswer(
          (_) async => SessionTokens(
            accessToken: 'opaque-access',
            refreshToken: 'opaque-refresh',
            accessExpiresAt: DateTime.utc(2027),
          ),
        );
        when(() => offlineLease.check(any()))
            .thenAnswer((_) async => LeaseStatus.expired);
        when(() => outboxRepository.countUnsynced()).thenAnswer((_) async => 2);
        when(() => outboxRepository.quarantinePending(ownerSubject: 'coach-1'))
            .thenAnswer((_) async => 2);
      },
      build: buildHardenedBloc,
      act: (bloc) => bloc.add(const AppStarted()),
      expect: () => [
        isA<Unauthenticated>()
            .having((s) => s.quarantinedCount, 'quarantinedCount', 2)
            .having(
              (s) => s.error?.code,
              'error.code',
              'OFFLINE_LEASE_EXPIRED',
            ),
      ],
      verify: (_) {
        verifyNever(() => purgeService.purge());
        verify(() => tokenVault.clearSession()).called(1);
      },
    );

    blocTest<AuthBloc, AuthState>(
      're-authenticating after purge/revocation calls ensureDatabaseOpen, '
      'restores quarantined edits for the owning coach, and triggers sync drain',
      setUp: () {
        when(() => authApi.login(any())).thenAnswer(
          (_) async => LoginResponse(
            accessToken: _jwtWithClaims({'sub': 'coach-1'}),
            refreshToken: 'fresh-refresh',
            accessExpiresAt: DateTime.utc(2027),
          ),
        );
        when(() => outboxRepository.restoreQuarantined(ownerSubject: 'coach-1'))
            .thenAnswer((_) async => 3);
      },
      build: buildHardenedBloc,
      act: (bloc) =>
          bloc.add(const LoginSubmitted(username: 'coach-1', password: 'pw')),
      expect: () => const [Authenticating(), Authenticated()],
      verify: (_) {
        verifyNever(() => purgeService.purge());
        expect(ensureDbOpenCalls, 1);
        expect(sessionRestoredCalls, 1);
        verify(
          () => outboxRepository.restoreQuarantined(ownerSubject: 'coach-1'),
        ).called(1);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'cross-account login (Coach B after Coach A) purges Coach A local DB '
      'BEFORE saving Coach B tokens or opening DB',
      setUp: () {
        when(() => authApi.login(any())).thenAnswer(
          (_) async => LoginResponse(
            accessToken: _jwtWithClaims({'sub': 'coach-2'}),
            refreshToken: 'coach2-refresh',
            accessExpiresAt: DateTime.utc(2027),
          ),
        );
      },
      build: buildHardenedBloc,
      act: (bloc) =>
          bloc.add(const LoginSubmitted(username: 'coach-2', password: 'pw')),
      expect: () => const [Authenticating(), Authenticated()],
      verify: (_) {
        verifyInOrder([
          () => purgeService.purge(),
          () => tokenVault.saveSession(
            accessToken: any(named: 'accessToken'),
            refreshToken: 'coach2-refresh',
            accessExpiresAt: any(named: 'accessExpiresAt'),
          ),
        ]);
        expect(ensureDbOpenCalls, 1);
        verify(
          () => outboxRepository.restoreQuarantined(ownerSubject: 'coach-2'),
        ).called(1);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'cross-account login entering MustChangePassword (mcp=true) purges '
      'prior coach DB BEFORE saving restricted tokens',
      setUp: () {
        when(() => authApi.login(any())).thenAnswer(
          (_) async => LoginResponse(
            accessToken: _jwtWithClaims({'sub': 'coach-2', 'mcp': 'true'}),
            refreshToken: 'coach2-mcp-refresh',
            accessExpiresAt: DateTime.utc(2027),
            mustChangePassword: true,
          ),
        );
      },
      build: buildHardenedBloc,
      act: (bloc) =>
          bloc.add(const LoginSubmitted(username: 'coach-2', password: 'pw')),
      expect: () => const [Authenticating(), MustChangePassword()],
      verify: (_) {
        verifyInOrder([
          () => purgeService.purge(),
          () => tokenVault.saveSession(
            accessToken: any(named: 'accessToken'),
            refreshToken: 'coach2-mcp-refresh',
            accessExpiresAt: any(named: 'accessExpiresAt'),
          ),
        ]);
        expect(ensureDbOpenCalls, 0);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'cross-account login entering RequiresMfaEnrollment (mfa_enroll=true) '
      'purges prior coach DB BEFORE saving restricted tokens',
      setUp: () {
        when(() => authApi.login(any())).thenAnswer(
          (_) async => LoginResponse(
            accessToken: _jwtWithClaims({
              'sub': 'coach-2',
              'mfa_enroll': 'true',
            }),
            refreshToken: 'coach2-mfa-refresh',
            accessExpiresAt: DateTime.utc(2027),
            requireMfaEnrollment: true,
          ),
        );
      },
      build: buildHardenedBloc,
      act: (bloc) =>
          bloc.add(const LoginSubmitted(username: 'coach-2', password: 'pw')),
      expect: () => const [Authenticating(), RequiresMfaEnrollment()],
      verify: (_) {
        verifyInOrder([
          () => purgeService.purge(),
          () => tokenVault.saveSession(
            accessToken: any(named: 'accessToken'),
            refreshToken: 'coach2-mfa-refresh',
            accessExpiresAt: any(named: 'accessExpiresAt'),
          ),
        ]);
        expect(ensureDbOpenCalls, 0);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'AppStarted with no active session and stored lastSubject opens DB '
      'before reading quarantined count',
      setUp: () {
        when(() => tokenVault.readSession()).thenAnswer((_) async => null);
        when(() => outboxRepository.countQuarantined(ownerSubject: 'coach-1'))
            .thenAnswer((_) async => 4);
      },
      build: buildHardenedBloc,
      act: (bloc) => bloc.add(const AppStarted()),
      expect: () => const [Unauthenticated(quarantinedCount: 4)],
      verify: (_) {
        expect(ensureDbOpenCalls, 1);
        verify(() => outboxRepository.countQuarantined(ownerSubject: 'coach-1'))
            .called(1);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'AppStarted with expired offline lease opens DB before checking '
      'countUnsynced',
      setUp: () {
        when(() => tokenVault.readSession()).thenAnswer(
          (_) async => SessionTokens(
            accessToken: _jwtWithClaims({'sub': 'coach-1'}),
            refreshToken: 'r',
            accessExpiresAt: DateTime.utc(2027),
          ),
        );
        when(() => offlineLease.check(any()))
            .thenAnswer((_) async => LeaseStatus.expired);
        when(() => outboxRepository.countUnsynced()).thenAnswer((_) async => 0);
      },
      build: buildHardenedBloc,
      act: (bloc) => bloc.add(const AppStarted()),
      expect: () => const [Unauthenticated()],
      verify: (_) {
        expect(ensureDbOpenCalls, 1);
        verify(() => outboxRepository.countUnsynced()).called(1);
        verify(() => purgeService.purge()).called(1);
      },
    );
  });

  group('Onboarding gates (MustChangePassword & RequiresMfaEnrollment)', () {
    late MockAuthTokenRefresher tokenRefresher;

    setUp(() {
      tokenRefresher = MockAuthTokenRefresher();
    });

    AuthBloc buildOnboardingBloc() => AuthBloc(
      authApi: authApi,
      tokenVault: tokenVault,
      purgeService: purgeService,
      offlineLease: offlineLease,
      tokenRefresher: tokenRefresher,
    );

    blocTest<AuthBloc, AuthState>(
      'LoginSubmitted with mustChangePassword transitions to MustChangePassword '
      'without renewing OfflineLease',
      setUp: () {
        when(() => authApi.login(any())).thenAnswer(
          (_) async => LoginResponse(
            accessToken: _jwtWithClaims({'sub': 'c1', 'mcp': 'true'}),
            refreshToken: 'mcp-refresh',
            accessExpiresAt: DateTime.utc(2027),
            mustChangePassword: true,
          ),
        );
      },
      build: buildOnboardingBloc,
      act: (bloc) =>
          bloc.add(const LoginSubmitted(username: 'coach', password: 'pw')),
      expect: () => const [Authenticating(), MustChangePassword()],
      verify: (_) {
        verifyNever(() => offlineLease.renewWithDefaultHorizon(any()));
        verify(() => offlineLease.clear()).called(1);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'AppStarted routes cold-restarted mcp=true JWT to MustChangePassword',
      setUp: () {
        when(() => tokenVault.readSession()).thenAnswer(
          (_) async => SessionTokens(
            accessToken: _jwtWithClaims({'sub': 'c1', 'mcp': 'true'}),
            refreshToken: 'mcp-refresh',
            accessExpiresAt: DateTime.utc(2027),
          ),
        );
      },
      build: buildOnboardingBloc,
      act: (bloc) => bloc.add(const AppStarted()),
      expect: () => const [MustChangePassword()],
    );

    blocTest<AuthBloc, AuthState>(
      'AppStarted routes cold-restarted mfa_enroll=true JWT to '
      'RequiresMfaEnrollment',
      setUp: () {
        when(() => tokenVault.readSession()).thenAnswer(
          (_) async => SessionTokens(
            accessToken: _jwtWithClaims({'sub': 'c1', 'mfa_enroll': 'true'}),
            refreshToken: 'mfa-refresh',
            accessExpiresAt: DateTime.utc(2027),
          ),
        );
      },
      build: buildOnboardingBloc,
      act: (bloc) => bloc.add(const AppStarted()),
      expect: () => const [RequiresMfaEnrollment()],
    );

    blocTest<AuthBloc, AuthState>(
      'ForcePasswordChangeSubmitted advances to RequiresMfaEnrollment when '
      'mfa_enroll follows mcp',
      setUp: () {
        when(() => tokenVault.readSession()).thenAnswer(
          (_) async => SessionTokens(
            accessToken: 'mcp-jwt',
            refreshToken: 'mcp-refresh',
            accessExpiresAt: DateTime.utc(2027),
          ),
        );
        when(
          () => authApi.forceChangePassword(
            newPassword: 'New#Password1',
            confirmPassword: 'New#Password1',
            refreshToken: 'mcp-refresh',
          ),
        ).thenAnswer(
          (_) async => LoginResponse(
            accessToken: _jwtWithClaims({'sub': 'c1', 'mfa_enroll': 'true'}),
            refreshToken: 'mfa-refresh',
            accessExpiresAt: DateTime.utc(2027),
            requireMfaEnrollment: true,
          ),
        );
      },
      build: buildOnboardingBloc,
      seed: () => const MustChangePassword(),
      act: (bloc) => bloc.add(
        const ForcePasswordChangeSubmitted(
          newPassword: 'New#Password1',
          confirmPassword: 'New#Password1',
        ),
      ),
      expect: () => const [Authenticating(), RequiresMfaEnrollment()],
    );

    blocTest<AuthBloc, AuthState>(
      'MfaEnrollmentConfirmed confirms 2FA, refreshes tokens to clear '
      'mfa_enroll, and transitions to Authenticated',
      setUp: () {
        when(() => authApi.confirm2fa(code: '123456')).thenAnswer(
          (_) async => const ConfirmTwoFactorResponse(
            message: 'ok',
            refreshRequired: true,
          ),
        );
        when(() => tokenRefresher.refresh()).thenAnswer(
          (_) async => SessionTokens(
            accessToken: _jwtWithClaims({'sub': 'c1'}),
            refreshToken: 'full-refresh',
            accessExpiresAt: DateTime.utc(2027),
          ),
        );
      },
      build: buildOnboardingBloc,
      seed: () => const RequiresMfaEnrollment(),
      act: (bloc) => bloc.add(const MfaEnrollmentConfirmed(code: '123456')),
      expect: () => const [Authenticating(), Authenticated()],
      verify: (_) {
        verify(() => authApi.confirm2fa(code: '123456')).called(1);
        verify(() => tokenRefresher.refresh()).called(1);
        verify(() => offlineLease.renewWithDefaultHorizon(any())).called(1);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'MfaEnrollmentConfirmed skips duplicate confirm2fa when retrying after a '
      'transient refresh failure',
      setUp: () {
        when(() => tokenRefresher.refresh()).thenAnswer(
          (_) async => SessionTokens(
            accessToken: _jwtWithClaims({'sub': 'c1'}),
            refreshToken: 'full-refresh-2',
            accessExpiresAt: DateTime.utc(2027),
          ),
        );
      },
      build: buildOnboardingBloc,
      seed: () => const RequiresMfaEnrollment(confirmationCompleted: true),
      act: (bloc) => bloc.add(const MfaEnrollmentConfirmed(code: '123456')),
      expect: () => const [Authenticating(), Authenticated()],
      verify: (_) {
        verifyNever(() => authApi.confirm2fa(code: any(named: 'code')));
        verify(() => tokenRefresher.refresh()).called(1);
      },
    );

    blocTest<AuthBloc, AuthState>(
      'SessionTokensRotated persists updated tokens and renews offline lease',
      build: buildOnboardingBloc,
      seed: () => const Authenticated(),
      act: (bloc) => bloc.add(
        SessionTokensRotated(
          LoginResponse(
            accessToken: _jwtWithClaims({'sub': 'c1'}),
            refreshToken: 'rotated-refresh',
            accessExpiresAt: DateTime.utc(2027),
          ),
        ),
      ),
      expect: () => const <AuthState>[],
      verify: (_) {
        verify(() => offlineLease.renewWithDefaultHorizon(any())).called(1);
        verify(
          () => tokenVault.saveSession(
            accessToken: any(named: 'accessToken'),
            refreshToken: 'rotated-refresh',
            accessExpiresAt: any(named: 'accessExpiresAt'),
          ),
        ).called(1);
      },
    );
  });
}

/// Minimal SafeBloc subclass for exercising the guard directly, isolated
/// from AuthBloc's own dependencies.
class _CounterBloc extends SafeBloc<Object, int> {
  _CounterBloc() : super(0) {
    on<Object>((event, emit) => emit(state + 1));
  }

  /// Test-only escape hatch that calls the (guarded) [emit] the way a bug,
  /// or any future code path that bypasses the handler-scoped `Emitter`,
  /// might.
  void forceEmit(int value) => emit(value);
}

/// A plain [Bloc] (no [SafeBloc] guard) used only as a control in the test
/// above, to prove `_CounterBloc.forceEmit` not throwing is because of
/// [SafeBloc]'s override, not some other reason (e.g. the call never
/// actually reaching `BlocBase.emit`).
class _UnguardedCounterBloc extends Bloc<Object, int> {
  _UnguardedCounterBloc() : super(0) {
    on<Object>((event, emit) => emit(state + 1));
  }

  void forceEmit(int value) => emit(value);
}
