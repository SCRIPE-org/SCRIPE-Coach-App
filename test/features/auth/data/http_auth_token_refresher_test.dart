import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scripe_coach/core/auth/token_vault.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/features/auth/data/http_auth_token_refresher.dart';

class MockTokenVault extends Mock implements TokenVault {}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this._handler, {this.cookies = const []});
  final List<String> cookies;

  final Future<(int, Map<String, dynamic>)> Function(RequestOptions options)
  _handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final (status, body) = await _handler(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        if (cookies.isNotEmpty) "set-cookie": cookies,
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _refreshedBody = <String, dynamic>{
  'accessToken': 'fresh-access',
  'refreshToken': 'fresh-refresh',
  'expiresAt': '2026-08-17T12:00:00.000Z',
  'requires2FA': false,
};

void main() {
  late MockTokenVault vault;

  setUp(() {
    vault = MockTokenVault();
  });

  test('returns the rotated token from Set-Cookie and rejects an incomplete rotation', () async {
    when(() => vault.readSession()).thenAnswer(
      (_) async => SessionTokens(
        accessToken: 'old',
        refreshToken: 'before',
        accessExpiresAt: DateTime.utc(2026),
      ),
    );
    final body = Map<String, dynamic>.of(_refreshedBody)
      ..remove('refreshToken');
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..httpClientAdapter = _FakeAdapter(
        (_) async => (200, body),
        cookies: ['scripe_refresh_token=next%2B%3D; Secure; HttpOnly; Path=/'],
      );
    final refresher = HttpAuthTokenRefresher(dio: dio, vault: vault);
    expect((await refresher.refresh()).refreshToken, 'next+=');
    dio.httpClientAdapter = _FakeAdapter((_) async => (200, body));
    await expectLater(refresher.refresh(), throwsA(isA<ServerException>()));
  });

  test(
    'reads the refresh token fresh from the vault on every call, never a '
    'captured value -- constructor takes a TokenVault, not a String',
    () async {
      when(() => vault.readSession()).thenAnswer(
        (_) async => SessionTokens(
          accessToken: 'stale-access',
          refreshToken: 'session-refresh-token',
          accessExpiresAt: DateTime.utc(2026),
        ),
      );
      final adapter = _FakeAdapter((_) async => (200, _refreshedBody));
      final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
        ..httpClientAdapter = adapter;
      final refresher = HttpAuthTokenRefresher(dio: dio, vault: vault);

      final tokens = await refresher.refresh();

      expect(adapter.requests.single.path, '/auth/customer-account/refresh');
      expect(adapter.requests.single.data, {
        'refreshToken': 'session-refresh-token',
      });
      expect(tokens.accessToken, 'fresh-access');
      expect(tokens.refreshToken, 'fresh-refresh');
    },
  );

  test(
    'a SESSION_REVOKED 401 throws UnauthorizedException with that code',
    () async {
      when(() => vault.readSession()).thenAnswer(
        (_) async => SessionTokens(
          accessToken: 'stale-access',
          refreshToken: 'dead-refresh',
          accessExpiresAt: DateTime.utc(2026),
        ),
      );
      final adapter = _FakeAdapter(
        (_) async => (
          401,
          {
            'statusCode': 401,
            'errorCode': 'SESSION_REVOKED',
            'message': 'Session revoked',
          },
        ),
      );
      final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
        ..httpClientAdapter = adapter;
      final refresher = HttpAuthTokenRefresher(dio: dio, vault: vault);

      AppException? thrown;
      try {
        await refresher.refresh();
      } on AppException catch (e) {
        thrown = e;
      }

      expect(thrown, isA<UnauthorizedException>());
      expect(thrown!.code, 'SESSION_REVOKED');
    },
  );

  test('a transport failure (no response reached) surfaces as its own '
      'exception type, not UnauthorizedException -- a connectivity blip '
      'must never look like a hard logout', () async {
    when(() => vault.readSession()).thenAnswer(
      (_) async => SessionTokens(
        accessToken: 'stale-access',
        refreshToken: 'some-refresh',
        accessExpiresAt: DateTime.utc(2026),
      ),
    );
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..httpClientAdapter = _ThrowingAdapter();
    final refresher = HttpAuthTokenRefresher(dio: dio, vault: vault);

    AppException? thrown;
    try {
      await refresher.refresh();
    } on AppException catch (e) {
      thrown = e;
    }

    expect(thrown, isNot(isA<UnauthorizedException>()));
  });

  test('no session in the vault throws UnauthorizedException without making '
      'a network call', () async {
    when(() => vault.readSession()).thenAnswer((_) async => null);
    final adapter = _FakeAdapter((_) async => (200, _refreshedBody));
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..httpClientAdapter = adapter;
    final refresher = HttpAuthTokenRefresher(dio: dio, vault: vault);

    AppException? thrown;
    try {
      await refresher.refresh();
    } on AppException catch (e) {
      thrown = e;
    }

    expect(thrown, isA<UnauthorizedException>());
    expect(adapter.requests, isEmpty);
  });

  test('a 200 with a malformed body throws ServerException, not '
      'UnauthorizedException -- a malformed body proves nothing about the '
      'refresh token itself, so it must not trip RefreshInterceptor\'s hard '
      'logout branch (which only fires on UnauthorizedException)', () async {
    when(() => vault.readSession()).thenAnswer(
      (_) async => SessionTokens(
        accessToken: 'stale-access',
        refreshToken: 'some-refresh',
        accessExpiresAt: DateTime.utc(2026),
      ),
    );
    final adapter = _FakeAdapter(
      (_) async => (200, const <String, dynamic>{'accessToken': 'a'}),
    );
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..httpClientAdapter = adapter;
    final refresher = HttpAuthTokenRefresher(dio: dio, vault: vault);

    AppException? thrown;
    try {
      await refresher.refresh();
    } on AppException catch (e) {
      thrown = e;
    } on TypeError catch (_) {
      fail('a malformed body must not escape as a raw TypeError');
    }

    expect(thrown, isA<ServerException>());
  });
}

class _ThrowingAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    throw const SocketExceptionStub();
  }

  @override
  void close({bool force = false}) {}
}

/// Minimal stand-in for `dart:io`'s `SocketException` -- dio's default
/// adapter wraps exactly this kind of low-level failure into a
/// `DioExceptionType.connectionError`, but this test only needs something
/// dio's `fetch` call can throw that is not itself a `DioException`, so the
/// `Dio` internals are what classify it, exactly as they would a real
/// socket failure.
class SocketExceptionStub implements Exception {
  const SocketExceptionStub();
}
