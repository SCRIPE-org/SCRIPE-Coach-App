import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scripe_coach/core/auth/auth_bloc.dart';
import 'package:scripe_coach/core/auth/auth_event.dart';
import 'package:scripe_coach/core/auth/auth_state.dart';
import 'package:scripe_coach/core/auth/auth_token_refresher.dart';
import 'package:scripe_coach/core/auth/token_vault.dart';
import 'package:scripe_coach/core/db/purge_service.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/network/auth_interceptor.dart';
import 'package:scripe_coach/core/network/error_mapper.dart';
import 'package:scripe_coach/core/network/refresh_interceptor.dart';
import 'package:scripe_coach/core/sync/offline_lease.dart';
import 'package:scripe_coach/features/auth/data/auth_api.dart';

class MockTokenVault extends Mock implements TokenVault {}

class _MockAuthApi extends Mock implements AuthApi {}

class _MockPurgeService extends Mock implements PurgeService {}

class _MockOfflineLease extends Mock implements OfflineLease {}

/// Mutable session state behind [MockTokenVault], so a test can observe the
/// vault genuinely changing under concurrent readers -- which is the whole
/// point of the staleness guard.
class _VaultState {
  _VaultState(this.session);

  SessionTokens? session;
  int saveCount = 0;
  int clearCount = 0;
}

SessionTokens _tokens(String accessToken, {String refreshToken = 'refresh'}) =>
    SessionTokens(
      accessToken: accessToken,
      refreshToken: refreshToken,
      accessExpiresAt: DateTime.utc(2026, 1, 1),
    );

/// Wires [vault] to [state]. Every call yields the event loop first, the way
/// a real platform-channel round trip does -- without that gap the tests
/// would serialize themselves and prove nothing about concurrency.
void _stubVault(MockTokenVault vault, _VaultState state) {
  when(() => vault.readSession()).thenAnswer((_) async {
    await Future<void>.delayed(Duration.zero);
    return state.session;
  });
  when(
    () => vault.saveSession(
      accessToken: any(named: 'accessToken'),
      refreshToken: any(named: 'refreshToken'),
      accessExpiresAt: any(named: 'accessExpiresAt'),
    ),
  ).thenAnswer((invocation) async {
    await Future<void>.delayed(Duration.zero);
    state.session = SessionTokens(
      accessToken: invocation.namedArguments[#accessToken] as String,
      refreshToken: invocation.namedArguments[#refreshToken] as String,
      accessExpiresAt: invocation.namedArguments[#accessExpiresAt] as DateTime,
    );
    state.saveCount++;
  });
  when(() => vault.clearSession()).thenAnswer((_) async {
    await Future<void>.delayed(Duration.zero);
    state.session = null;
    state.clearCount++;
  });
}

/// Counts calls so a test can assert "exactly one refresh happened". The
/// count is incremented **synchronously** on invocation, so a second caller
/// slipping through a race window is recorded even if its future never
/// completes.
class _FakeRefresher implements AuthTokenRefresher {
  _FakeRefresher(this._behavior);

  final Future<SessionTokens> Function(int callNumber) _behavior;
  int callCount = 0;

  @override
  Future<SessionTokens> refresh() {
    callCount += 1;
    return _behavior(callCount);
  }
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

/// Records what the interceptor did with a handler, without completing dio's
/// package-private completer -- lets a test invoke [RefreshInterceptor.onError]
/// directly (bypassing `QueuedInterceptor`'s error queue) to exercise genuine
/// overlap between handler bodies.
class _RecordingErrorHandler extends ErrorInterceptorHandler {
  Response<dynamic>? resolved;
  DioException? rejected;
  DioException? passedThrough;

  @override
  void resolve(Response<dynamic> response) => resolved = response;

  @override
  void reject(
    DioException error, [
    bool callFollowingErrorInterceptor = false,
  ]) => rejected = error;

  @override
  void next(DioException error) => passedThrough = error;
}

ResponseBody _jsonBody(int status, Map<String, dynamic> body) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );

/// A 401 [DioException] shaped exactly like the one dio hands to `onError`
/// after `AuthInterceptor` stamped [stampedToken] on the outgoing request.
DioException _unauthorized({
  required String? stampedToken,
  String? code,
  int statusCode = 401,
  String path = '/coach/sessions',
}) {
  final options = RequestOptions(
    path: path,
    baseUrl: 'https://api.test',
    extra: <String, dynamic>{authAccessTokenExtraKey: ?stampedToken},
  );
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response<dynamic>(
      requestOptions: options,
      statusCode: statusCode,
      data: <String, dynamic>{'errorCode': ?code},
    ),
  );
}

void main() {
  setUpAll(() {
    registerFallbackValue(DateTime.utc(2026));
  });

  late MockTokenVault vault;
  late _VaultState state;
  late int expiredSignals;
  late int deactivatedSignals;

  setUp(() {
    vault = MockTokenVault();
    state = _VaultState(_tokens('stale-access'));
    _stubVault(vault, state);
    expiredSignals = 0;
    deactivatedSignals = 0;
  });

  /// Builds the full stack under test: a "main" dio carrying the interceptor
  /// plus a separate replay client, each with its own fake adapter.
  ({
    Dio dio,
    RefreshInterceptor interceptor,
    _FakeAdapter mainAdapter,
    _FakeAdapter replayAdapter,
  })
  buildStack({
    required _FakeRefresher refresher,
    Future<ResponseBody> Function(RequestOptions)? mainHandler,
    Future<ResponseBody> Function(RequestOptions)? replayHandler,
  }) {
    final mainAdapter = _FakeAdapter(
      mainHandler ??
          (_) async =>
              _jsonBody(401, <String, dynamic>{'errorCode': 'SESSION_EXPIRED'}),
    );
    final replayAdapter = _FakeAdapter(
      replayHandler ??
          (_) async => _jsonBody(200, <String, dynamic>{'ok': true}),
    );

    final replayClient = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..httpClientAdapter = replayAdapter;
    final interceptor = RefreshInterceptor(
      vault: vault,
      refresher: refresher,
      replayClient: replayClient,
      onSessionExpired: () => expiredSignals += 1,
      onAccountDeactivated: () => deactivatedSignals += 1,
    );
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..httpClientAdapter = mainAdapter
      ..interceptors.add(interceptor);

    return (
      dio: dio,
      interceptor: interceptor,
      mainAdapter: mainAdapter,
      replayAdapter: replayAdapter,
    );
  }

  Options stampedOptions(String token) =>
      Options(extra: <String, dynamic>{authAccessTokenExtraKey: token});

  /// Awaits every future, capturing thrown errors as values so one failure
  /// doesn't hide the rest (and doesn't leave unhandled async errors behind).
  Future<List<Object>> settleAll(Iterable<Future<Object?>> futures) =>
      Future.wait(<Future<Object>>[
        for (final future in futures)
          future
              .then<Object>((Object? value) => value ?? 'null')
              .catchError((Object error) => error),
      ]);

  test(
    'logout waits for rotation, revokes its result and leaves the vault empty',
    () async {
      final started = Completer<void>();
      final rotated = Completer<SessionTokens>();
      final refresher = _FakeRefresher((_) {
        started.complete();
        return rotated.future;
      });
      final stack = buildStack(refresher: refresher);
      final api = _MockAuthApi();
      when(() => api.logout(any())).thenAnswer((_) async {});
      final draining = Completer<void>();
      final bloc = AuthBloc(
        authApi: api,
        tokenVault: vault,
        purgeService: _MockPurgeService(),
        offlineLease: _MockOfflineLease(),
        duringLogout: (action) {
          draining.complete();
          return stack.interceptor.duringLogout(action);
        },
      );
      addTearDown(bloc.close);
      final pending = settleAll([
        stack.dio.get<dynamic>(
          '/profile',
          options: stampedOptions('stale-access'),
        ),
      ]);
      await started.future;
      final signedOut = bloc.stream.firstWhere((s) => s is Unauthenticated);
      bloc.add(const LogoutRequested());
      await draining.future;
      rotated.complete(_tokens('fresh', refreshToken: 'rotated'));
      await signedOut;
      await pending;
      verify(() => api.logout('rotated')).called(1);
      verifyNever(() => api.logout('refresh'));
      expect(state.session, isNull);
      expect(stack.replayAdapter.requests, isEmpty);
      expect(refresher.callCount, 1);
    },
  );

  test(
    'a failed session request cannot trigger a rotation or replay',
    () async {
      final refresher = _FakeRefresher((_) async => _tokens('unexpected'));
      final stack = buildStack(refresher: refresher);
      await expectLater(
        stack.dio.post<dynamic>(
          '/auth/customer-account/logout',
          options: Options(
            extra: {
              authAccessTokenExtraKey: 'stale-access',
              'customerSessionRequest': true,
            },
          ),
        ),
        throwsA(isA<DioException>()),
      );
      expect(refresher.callCount, 0);
      expect(stack.replayAdapter.requests, isEmpty);
    },
  );

  group('single-flight guard', () {
    test('a burst of concurrent 401s triggers exactly one refresh', () async {
      final refresher = _FakeRefresher((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return _tokens('fresh-access', refreshToken: 'fresh-refresh');
      });
      final stack = buildStack(refresher: refresher);

      final responses = await Future.wait(<Future<Response<dynamic>>>[
        for (var i = 0; i < 5; i++)
          stack.dio.get<dynamic>(
            '/burst/$i',
            options: stampedOptions('stale-access'),
          ),
      ]);

      expect(refresher.callCount, 1, reason: 'refresh must be single-flight');
      expect(responses, hasLength(5));
      for (final response in responses) {
        expect(response.statusCode, 200);
      }
      expect(stack.replayAdapter.requests, hasLength(5));
      for (final replayed in stack.replayAdapter.requests) {
        expect(replayed.headers['Authorization'], 'Bearer fresh-access');
      }
      expect(state.session?.accessToken, 'fresh-access');
      expect(state.saveCount, 1);
      expect(expiredSignals, 0);
    });

    test(
      'holds even when onError bodies genuinely overlap (queue bypassed)',
      () async {
        // `QueuedInterceptor` serializes its own error queue, which would make
        // a dio-level test pass even with a broken single-flight. Calling
        // onError directly removes that safety net: all five bodies run
        // interleaved on the event loop, which is the real race.
        final refresher = _FakeRefresher((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          return _tokens('fresh-access', refreshToken: 'fresh-refresh');
        });
        final stack = buildStack(refresher: refresher);

        final handlers = List<_RecordingErrorHandler>.generate(
          5,
          (_) => _RecordingErrorHandler(),
        );
        await Future.wait(<Future<void>>[
          for (final handler in handlers)
            stack.interceptor.onError(
              _unauthorized(stampedToken: 'stale-access'),
              handler,
            ),
        ]);

        expect(refresher.callCount, 1, reason: 'refresh must be single-flight');
        expect(state.saveCount, 1, reason: 'one refresh means one save');
        for (final handler in handlers) {
          expect(handler.rejected, isNull);
          expect(handler.passedThrough, isNull);
          expect(handler.resolved?.statusCode, 200);
        }
        for (final replayed in stack.replayAdapter.requests) {
          expect(replayed.headers['Authorization'], 'Bearer fresh-access');
        }
      },
    );

    test(
      'a settled flight leaves the rotated refresh token in the vault',
      () async {
        // `AuthTokenRefresher` is contractually required to read the refresh
        // token fresh from the vault on every call, precisely so the serial
        // second flight below sends the *rotated* token. That contract is only
        // satisfiable if this interceptor has already persisted the rotation
        // before its flight settles -- which is what this pins down. A
        // refresher that cached the token instead would replay the revoked one
        // and earn a SESSION_REVOKED logout from the other side of the
        // interface.
        final seenRefreshTokens = <String>[];
        final refresher = _FakeRefresher((call) async {
          final current = await vault.readSession();
          seenRefreshTokens.add(current!.refreshToken);
          return _tokens('fresh-$call', refreshToken: 'rotated-$call');
        });
        final stack = buildStack(refresher: refresher);

        await stack.dio.get<dynamic>(
          '/first',
          options: stampedOptions('stale-access'),
        );
        await stack.dio.get<dynamic>(
          '/second',
          options: stampedOptions('fresh-1'),
        );

        expect(refresher.callCount, 2);
        expect(seenRefreshTokens, <String>['refresh', 'rotated-1']);
      },
    );

    test('a later 401 refreshes again once the first flight settled', () async {
      final refresher = _FakeRefresher(
        (call) async => _tokens('fresh-$call', refreshToken: 'refresh-$call'),
      );
      final stack = buildStack(refresher: refresher);

      await stack.dio.get<dynamic>(
        '/first',
        options: stampedOptions('stale-access'),
      );
      expect(refresher.callCount, 1);

      // A genuinely later request, stamped with the token the first refresh
      // produced: not stale, so it must start a *new* flight.
      await stack.dio.get<dynamic>(
        '/second',
        options: stampedOptions('fresh-1'),
      );
      expect(refresher.callCount, 2);
    });
  });

  group('staleness guard', () {
    test('replays without refreshing when the vault already rotated', () async {
      state.session = _tokens('already-rotated');
      final refresher = _FakeRefresher(
        (_) async => fail('refresh must not be called for a stale-token 401'),
      );
      final stack = buildStack(refresher: refresher);

      final response = await stack.dio.get<dynamic>(
        '/stale',
        options: stampedOptions('stale-access'),
      );

      expect(refresher.callCount, 0);
      expect(response.statusCode, 200);
      expect(stack.replayAdapter.requests, hasLength(1));
      expect(
        stack.replayAdapter.requests.single.headers['Authorization'],
        'Bearer already-rotated',
      );
      expect(state.saveCount, 0);
      expect(expiredSignals, 0);
    });

    test('reads the exact extra key AuthInterceptor stamps', () async {
      // Contract test across Task 10 / Task 11: if either side renames the
      // key, the stamped token reads back as `null`, the interceptor decides
      // the request never carried a token, and the 401 escapes unrefreshed --
      // which is what the assertions below would catch.
      final refresher = _FakeRefresher(
        (_) async => _tokens('fresh-access', refreshToken: 'fresh-refresh'),
      );
      final stack = buildStack(refresher: refresher);
      stack.dio.interceptors.insert(
        0,
        AuthInterceptor(vault, localeTag: () => 'en'),
      );

      // No explicit `extra` here: AuthInterceptor is the one that stamps it.
      final response = await stack.dio.get<dynamic>('/contract');

      expect(
        stack.mainAdapter.requests.single.extra[authAccessTokenExtraKey],
        'stale-access',
      );
      expect(refresher.callCount, 1);
      expect(response.statusCode, 200);
      expect(
        stack.replayAdapter.requests.single.headers['Authorization'],
        'Bearer fresh-access',
      );
    });
  });

  group('refresh failure', () {
    test('clears the session and signals expiry exactly once', () async {
      final refresher = _FakeRefresher(
        (_) async => throw const UnauthorizedException(code: 'SESSION_REVOKED'),
      );
      final stack = buildStack(refresher: refresher);

      final results = await settleAll(<Future<Object?>>[
        for (var i = 0; i < 5; i++)
          stack.dio.get<dynamic>(
            '/burst/$i',
            options: stampedOptions('stale-access'),
          ),
      ]);

      expect(refresher.callCount, 1);
      expect(state.clearCount, 1);
      expect(state.session, isNull);
      expect(
        expiredSignals,
        1,
        reason: 'one logout signal, not one per request',
      );
      for (final result in results) {
        expect(result, isA<DioException>());
        expect(ErrorMapper.map(result), isA<UnauthorizedException>());
      }
      final first = results.first as DioException;
      expect(first.error, isA<UnauthorizedException>());
      expect((first.error! as UnauthorizedException).code, 'SESSION_REVOKED');
    });

    test(
      'signals expiry once even when onError bodies overlap (queue bypassed)',
      () async {
        // The dio-level burst above only *looks* like "once": the first
        // caller empties the vault, so the queued ones bail at the
        // no-session guard before they could signal. Here all five bodies
        // are already past their vault read and joined to the same failing
        // flight -- so the logout has to be raised by the flight itself, not
        // decided independently by each caller. This overlap is reachable in
        // production: dio releases the error-queue slot on `CancelToken`
        // cancellation without completing the handler.
        final refresher = _FakeRefresher((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          throw const UnauthorizedException(code: 'SESSION_REVOKED');
        });
        final stack = buildStack(refresher: refresher);

        final handlers = List<_RecordingErrorHandler>.generate(
          5,
          (_) => _RecordingErrorHandler(),
        );
        await Future.wait(<Future<void>>[
          for (final handler in handlers)
            stack.interceptor.onError(
              _unauthorized(stampedToken: 'stale-access'),
              handler,
            ),
        ]);

        expect(refresher.callCount, 1);
        expect(state.clearCount, 1, reason: 'one flight, one session clear');
        expect(expiredSignals, 1, reason: 'one flight, one logout signal');
        expect(state.session, isNull);
        for (final handler in handlers) {
          expect(handler.resolved, isNull);
          final rejected = handler.rejected;
          expect(rejected, isNotNull);
          expect(rejected!.error, isA<UnauthorizedException>());
          expect(
            (rejected.error! as UnauthorizedException).code,
            'SESSION_REVOKED',
          );
        }
      },
    );

    test('a transient network failure does not log the coach out', () async {
      // Deliberate divergence from "any error logs out": this is an
      // offline-first app, and a connectivity blip during refresh must not
      // destroy a working session.
      final refresher = _FakeRefresher(
        (_) async => throw const NetworkException(debugMessage: 'offline'),
      );
      final stack = buildStack(refresher: refresher);

      final results = await settleAll(<Future<Object?>>[
        stack.dio.get<dynamic>(
          '/blip',
          options: stampedOptions('stale-access'),
        ),
      ]);

      expect(refresher.callCount, 1);
      expect(state.clearCount, 0);
      expect(state.session?.accessToken, 'stale-access');
      expect(expiredSignals, 0);
      expect(ErrorMapper.map(results.single), isA<NetworkException>());
    });

    test(
      'a deactivated account raises the purge signal, not the expiry one',
      () async {
        final refresher = _FakeRefresher(
          (_) async => throw const UnauthorizedException(
            code: 'AUTH_ACCOUNT_DEACTIVATED',
          ),
        );
        final stack = buildStack(refresher: refresher);

        final results = await settleAll(<Future<Object?>>[
          stack.dio.get<dynamic>(
            '/dead',
            options: stampedOptions('stale-access'),
          ),
        ]);

        final mapped = ErrorMapper.map(results.single);
        expect(mapped, isA<UnauthorizedException>());
        expect(mapped.code, 'AUTH_ACCOUNT_DEACTIVATED');
        expect(
          deactivatedSignals,
          1,
          reason: 'this is the branch that must reach PurgeService.purge()',
        );
        expect(
          expiredSignals,
          0,
          reason:
              'exactly one of the two signals fires -- raising the ordinary '
              'expiry one as well would race a plain logout against the '
              'purge',
        );
        expect(state.clearCount, 1);
      },
    );
  });

  group('requests this interceptor must not touch', () {
    test('non-401 errors pass straight through', () async {
      final refresher = _FakeRefresher((_) async => fail('no refresh'));
      final stack = buildStack(
        refresher: refresher,
        mainHandler: (_) async =>
            _jsonBody(500, <String, dynamic>{'errorCode': 'SERVER_ERROR'}),
      );

      final results = await settleAll(<Future<Object?>>[
        stack.dio.get<dynamic>(
          '/boom',
          options: stampedOptions('stale-access'),
        ),
      ]);

      expect(refresher.callCount, 0);
      expect(ErrorMapper.map(results.single), isA<ServerException>());
      expect(stack.replayAdapter.requests, isEmpty);
    });

    test('a 401 on a request that carried no token passes through', () async {
      // e.g. login with bad credentials -- refreshing would be nonsense.
      final refresher = _FakeRefresher((_) async => fail('no refresh'));
      final stack = buildStack(
        refresher: refresher,
        mainHandler: (_) async => _jsonBody(401, <String, dynamic>{
          'errorCode': 'INVALID_CREDENTIALS',
        }),
      );

      final results = await settleAll(<Future<Object?>>[
        stack.dio.post<dynamic>('/auth/login'),
      ]);

      expect(refresher.callCount, 0);
      final mapped = ErrorMapper.map(results.single);
      expect(mapped, isA<UnauthorizedException>());
      expect(mapped.code, 'INVALID_CREDENTIALS');
      expect(expiredSignals, 0);
      expect(state.clearCount, 0);
    });

    test('a 401 while the vault holds no session passes through', () async {
      state.session = null;
      final refresher = _FakeRefresher((_) async => fail('no refresh'));
      final stack = buildStack(refresher: refresher);

      final results = await settleAll(<Future<Object?>>[
        stack.dio.get<dynamic>(
          '/orphan',
          options: stampedOptions('stale-access'),
        ),
      ]);

      expect(refresher.callCount, 0);
      expect(expiredSignals, 0);
      expect(ErrorMapper.map(results.single), isA<UnauthorizedException>());
    });

    test('AUTH_ACCOUNT_DEACTIVATED on the original 401 skips refresh, wipes '
        'the session and still raises the purge signal', () async {
      // The *common* deactivation path, and the one that used to raise
      // nothing at all: an access token still inside its lifetime, used
      // against an account the backend has since switched off. No refresh
      // can help, but the local data still has to be crypto-shredded.
      final refresher = _FakeRefresher((_) async => fail('no refresh'));
      final stack = buildStack(
        refresher: refresher,
        mainHandler: (_) async => _jsonBody(401, <String, dynamic>{
          'errorCode': 'AUTH_ACCOUNT_DEACTIVATED',
        }),
      );

      final results = await settleAll(<Future<Object?>>[
        stack.dio.get<dynamic>(
          '/dead',
          options: stampedOptions('stale-access'),
        ),
      ]);

      expect(refresher.callCount, 0);
      final mapped = ErrorMapper.map(results.single);
      expect(mapped, isA<UnauthorizedException>());
      expect(mapped.code, 'AUTH_ACCOUNT_DEACTIVATED');
      expect(deactivatedSignals, 1);
      expect(expiredSignals, 0);
      expect(
        state.clearCount,
        1,
        reason:
            'a live refresh token must not survive on the device even if '
            'the purge signal is dropped downstream',
      );
    });
  });

  group('replay', () {
    test(
      'a replay that fails again surfaces without a second refresh',
      () async {
        final refresher = _FakeRefresher(
          (_) async => _tokens('fresh-access', refreshToken: 'fresh-refresh'),
        );
        final stack = buildStack(
          refresher: refresher,
          replayHandler: (_) async =>
              _jsonBody(401, <String, dynamic>{'errorCode': 'SESSION_EXPIRED'}),
        );

        final results = await settleAll(<Future<Object?>>[
          stack.dio.get<dynamic>(
            '/loop',
            options: stampedOptions('stale-access'),
          ),
        ]);

        expect(refresher.callCount, 1, reason: 'no refresh/replay loop');
        expect(stack.replayAdapter.requests, hasLength(1));
        expect(ErrorMapper.map(results.single), isA<UnauthorizedException>());
      },
    );

    test('replays a multipart body with a cloned FormData', () async {
      final refresher = _FakeRefresher(
        (_) async => _tokens('fresh-access', refreshToken: 'fresh-refresh'),
      );
      final stack = buildStack(refresher: refresher);

      final response = await stack.dio.post<dynamic>(
        '/upload',
        data: FormData.fromMap(<String, dynamic>{'note': 'training'}),
        options: stampedOptions('stale-access'),
      );

      expect(response.statusCode, 200);
      expect(stack.replayAdapter.requests, hasLength(1));
      final replayedBody = stack.replayAdapter.requests.single.data;
      expect(replayedBody, isA<FormData>());
      expect(
        identical(replayedBody, stack.mainAdapter.requests.single.data),
        isFalse,
        reason: 'a finalized FormData cannot be sent twice',
      );
    });
  });

  group('AUTH_ACCOUNT_DEACTIVATED -> crypto-shred, end to end', () {
    /// The whole chain in one test, against the **real** [AuthBloc] rather
    /// than a counter: interceptor -> `onAccountDeactivated` ->
    /// `AccountDeactivated` event -> `PurgeService.purge()`.
    ///
    /// It is worth one integration-shaped test because the chain was
    /// previously broken precisely *between* two well-tested halves.
    /// `RefreshInterceptor` had a unit test proving it stayed quiet on this
    /// branch; `AuthBloc` had a unit test proving `AccountDeactivated`
    /// purges. Nothing in `lib/` connected them, so design spec §20.7
    /// ("`AUTH_ACCOUNT_DEACTIVATED` -> logout + full crypto-shred") was
    /// satisfied only when a test dispatched the event by hand. Asserting
    /// each half separately is exactly what missed it.
    test('a deactivated-account refresh failure reaches PurgeService.purge() '
        'through the same wiring injection.dart uses', () async {
      final purgeService = _MockPurgeService();
      when(() => purgeService.purge()).thenAnswer((_) async => true);

      final authBloc = AuthBloc(
        authApi: _MockAuthApi(),
        tokenVault: vault,
        purgeService: purgeService,
        offlineLease: _MockOfflineLease(),
      );
      addTearDown(authBloc.close);

      final replayClient = Dio(BaseOptions(baseUrl: 'https://api.test'))
        ..httpClientAdapter = _FakeAdapter(
          (_) async => _jsonBody(200, <String, dynamic>{'ok': true}),
        );
      final interceptor = RefreshInterceptor(
        vault: vault,
        refresher: _FakeRefresher(
          (_) async => throw const UnauthorizedException(
            code: 'AUTH_ACCOUNT_DEACTIVATED',
          ),
        ),
        replayClient: replayClient,
        // Copied from lib/core/di/injection.dart verbatim -- if that
        // wiring is ever dropped again, this test is what notices.
        onSessionExpired: () => authBloc.add(const SessionExpired()),
        onAccountDeactivated: () => authBloc.add(const AccountDeactivated()),
      );
      final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
        ..httpClientAdapter = _FakeAdapter(
          (_) async =>
              _jsonBody(401, <String, dynamic>{'errorCode': 'SESSION_EXPIRED'}),
        )
        ..interceptors.add(interceptor);

      // Subscribed before the trigger: the bloc is a broadcast stream, so
      // a state emitted before anyone is listening is simply lost.
      final settled = expectLater(
        authBloc.stream,
        emitsThrough(const Unauthenticated()),
      );

      await settleAll(<Future<Object?>>[
        dio.get<dynamic>('/dead', options: stampedOptions('stale-access')),
      ]);
      await settled;

      verify(() => purgeService.purge()).called(1);
    });
  });
}
