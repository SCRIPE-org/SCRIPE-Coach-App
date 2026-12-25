import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/network/api_client.dart';
import 'package:scripe_coach/features/auth/data/auth_api.dart';
import 'package:scripe_coach/features/auth/data/customer_session_response.dart';
import 'package:scripe_coach/features/auth/data/models/login_request.dart';

/// Records every request it sees and answers with a canned status/body --
/// same shape as the fake adapter in `refresh_interceptor_test.dart`, kept
/// local per this file's existing convention (`MockTokenVault` etc. are
/// duplicated per test file across this suite rather than shared).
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

AuthApi _buildApi(_FakeAdapter adapter) {
  final apiClient = ApiClient(baseUrl: 'https://api.test');
  apiClient.dio.httpClientAdapter = adapter;
  return AuthApi(apiClient);
}

const _successBody = <String, dynamic>{
  'accessToken': 'access-abc',
  'refreshToken': 'refresh-abc',
  'expiresAt': '2026-08-17T11:00:00.000Z',
  'requires2FA': false,
  'staySignedIn': false,
  'mustChangePassword': false,
  'requiresWorkspaceSelection': false,
};

void main() {
  test('rejects HTTP and cross-origin sessions even with JSON tokens', () {
    for (final redirected in [false, true]) {
      final response = Response<Map<String, dynamic>>(
        requestOptions: RequestOptions(
          path: redirected ? 'https://api.test/login' : 'http://api.test/login',
        ),
        redirects: [
          if (redirected)
            RedirectRecord(303, 'GET', Uri.parse('https://other.test/login')),
        ],
        data: _successBody,
      );
      expect(
        () => decodeCustomerSession(response),
        throwsA(isA<ServerException>()),
      );
    }
  });

  group('AuthApi.login', () {
    test(
      'reads the customer session cookie on login and MFA completion',
      () async {
        final body = Map<String, dynamic>.of(_successBody)
          ..remove('refreshToken');
        final adapter = _FakeAdapter(
          (_) async => (200, body),
          cookies: [
            'scripe.oidc.session=; max-age=0; path=/; secure; httponly',
            'scripe_refresh_token=abc%2B%2F%3D; path=/; secure; samesite=lax; httponly',
          ],
        );
        final api = _buildApi(adapter);
        final login = await api.login(
          const LoginRequest(username: 'coach', password: 'test'),
        );
        final verified = await api.submit2fa(
          identifier: 'coach',
          password: 'test',
          code: '123456',
        );
        expect(login.refreshToken, 'abc+/=');
        expect(verified.refreshToken, 'abc+/=');
        expect(body.containsKey('refreshToken'), isFalse);
      },
    );

    test(
      'rejects incomplete or ambiguous sessions without exposing cookie values',
      () async {
        final body = Map<String, dynamic>.of(_successBody)
          ..remove('refreshToken');
        for (final cookies in <List<String>>[
          [],
          ['other_refresh_token=unrelated; Secure; HttpOnly'],
          ['scripe_refresh_token=revoked; Max-Age=0; Secure; HttpOnly'],
          [
            'scripe_refresh_token=first; Secure; HttpOnly',
            'scripe_refresh_token=second; Secure; HttpOnly',
          ],
          ['scripe_refresh_token=bad%xx; Secure; HttpOnly'],
          ['scripe_refresh_token=unsafe; Secure'],
          ['scripe_refresh_token=unsafe; HttpOnly'],
        ]) {
          final api = _buildApi(
            _FakeAdapter((_) async => (200, body), cookies: cookies),
          );
          await expectLater(
            api.login(const LoginRequest(username: 'coach', password: 'test')),
            throwsA(isA<ServerException>()),
          );
        }
      },
    );
    test(
      'rejects conflicting JSON and cookie tokens without diagnostic values',
      () async {
        final api = _buildApi(
          _FakeAdapter(
            (_) async => (200, _successBody),
            cookies: ['scripe_refresh_token=different; Secure; HttpOnly'],
          ),
        );
        await expectLater(
          api.login(const LoginRequest(username: 'coach', password: 'test')),
          throwsA(
            isA<ServerException>().having(
              (e) => e.debugMessage,
              'redacted error',
              'Invalid customer session response',
            ),
          ),
        );
      },
    );

    test('POSTs /auth/customer-account/login with the LoginRequest shape and parses the '
        'response', () async {
      final adapter = _FakeAdapter((_) async => (200, _successBody));
      final api = _buildApi(adapter);

      final response = await api.login(
        const LoginRequest(
          username: 'coach1',
          password: 'secret',
          deviceInfo: 'iOS - iPhone',
        ),
      );

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.single.path, '/auth/customer-account/login');
      expect(adapter.requests.single.method, 'POST');
      expect(adapter.requests.single.data, {
        'username': 'coach1',
        'password': 'secret',
        'deviceInfo': 'iOS - iPhone',
      });
      expect(response.accessToken, 'access-abc');
      expect(response.requires2fa, isFalse);
    });

    test('a 401 with AUTH_ACCOUNT_LOCKED throws UnauthorizedException carrying '
        'that code', () async {
      final adapter = _FakeAdapter(
        (_) async => (
          401,
          {
            'statusCode': 401,
            'errorCode': 'AUTH_ACCOUNT_LOCKED',
            'message': 'Account locked',
          },
        ),
      );
      final api = _buildApi(adapter);

      AppException? thrown;
      try {
        await api.login(
          const LoginRequest(username: 'coach1', password: 'wrong'),
        );
      } on AppException catch (e) {
        thrown = e;
      }

      expect(thrown, isA<UnauthorizedException>());
      expect(thrown!.code, 'AUTH_ACCOUNT_LOCKED');
    });

    test(
      'a 2FA-required response carries requires2fa=true and empty tokens',
      () async {
        final adapter = _FakeAdapter(
          (_) async => (
            200,
            {
              ..._successBody,
              'requires2FA': true,
              'accessToken': '',
              'refreshToken': '',
            },
          ),
        );
        final api = _buildApi(adapter);

        final response = await api.login(
          const LoginRequest(username: 'coach1', password: 'secret'),
        );

        expect(response.requires2fa, isTrue);
        expect(response.accessToken, isEmpty);
      },
    );

    test('a 200 with an empty body throws ServerException instead of an '
        'untyped DateTime.parse crash (LoginResponse.accessExpiresAt is '
        'required, and response.data ?? {} guarantees fromJson sees a body '
        'with no expiresAt key at all here)', () async {
      final adapter = _FakeAdapter(
        (_) async => (200, const <String, dynamic>{}),
      );
      final api = _buildApi(adapter);

      AppException? thrown;
      try {
        await api.login(
          const LoginRequest(username: 'coach1', password: 'secret'),
        );
      } on AppException catch (e) {
        thrown = e;
      } on TypeError catch (_) {
        fail('a malformed body must not escape as a raw TypeError');
      }

      expect(thrown, isA<ServerException>());
    });
  });

  group('AuthApi.submit2fa', () {
    test(
      'POSTs /auth/customer-account/2fa/verify with identifier/password/code',
      () async {
        final adapter = _FakeAdapter((_) async => (200, _successBody));
        final api = _buildApi(adapter);

        final response = await api.submit2fa(
          identifier: 'coach1',
          password: 'secret',
          code: '123456',
        );

        expect(
          adapter.requests.single.path,
          '/auth/customer-account/2fa/verify',
        );
        expect(adapter.requests.single.data, {
          'identifier': 'coach1',
          'password': 'secret',
          'code': '123456',
        });
        expect(response.accessToken, 'access-abc');
      },
    );

    // Real codes from Core.Application/Localization/ErrorCodes.cs (verified
    // against VerifyCustomerAccount2FACommandHandler.cs, which returns Error.Validation
    // -- 422 -- for all three): TwoFactorInvalidCode = "2FA_INVALID_CODE"
    // (line 193), TwoFactorCodeAlreadyUsed = "2FA_CODE_ALREADY_USED" (line
    // 202), TwoFactorNotEnabled = "2FA_NOT_ENABLED" (line 187). Not
    // "TWO_FACTOR_*" -- that was an invented prefix that never appears on
    // the backend.
    test('an invalid code throws with the backend errorCode', () async {
      final adapter = _FakeAdapter(
        (_) async => (
          422,
          {
            'statusCode': 422,
            'errorCode': '2FA_INVALID_CODE',
            'message': 'Invalid code',
          },
        ),
      );
      final api = _buildApi(adapter);

      AppException? thrown;
      try {
        await api.submit2fa(
          identifier: 'coach1',
          password: 'secret',
          code: '000000',
        );
      } on AppException catch (e) {
        thrown = e;
      }

      expect(thrown, isA<ValidationException>());
      expect(thrown!.code, '2FA_INVALID_CODE');
    });

    test('a replayed code throws 2FA_CODE_ALREADY_USED', () async {
      final adapter = _FakeAdapter(
        (_) async => (
          422,
          {
            'statusCode': 422,
            'errorCode': '2FA_CODE_ALREADY_USED',
            'message': 'Code already used',
          },
        ),
      );
      final api = _buildApi(adapter);

      AppException? thrown;
      try {
        await api.submit2fa(
          identifier: 'coach1',
          password: 'secret',
          code: '123456',
        );
      } on AppException catch (e) {
        thrown = e;
      }

      expect(thrown, isA<ValidationException>());
      expect(thrown!.code, '2FA_CODE_ALREADY_USED');
    });

    test('2FA_NOT_ENABLED throws when the account\'s 2FA was disabled between '
        'the initial login and this call (VerifyCustomerAccount2FACommandHandler.cs:64-71)', () async {
      final adapter = _FakeAdapter(
        (_) async => (
          422,
          {
            'statusCode': 422,
            'errorCode': '2FA_NOT_ENABLED',
            'message': '2FA is not enabled',
          },
        ),
      );
      final api = _buildApi(adapter);

      AppException? thrown;
      try {
        await api.submit2fa(
          identifier: 'coach1',
          password: 'secret',
          code: '123456',
        );
      } on AppException catch (e) {
        thrown = e;
      }

      expect(thrown, isA<ValidationException>());
      expect(thrown!.code, '2FA_NOT_ENABLED');
    });

    test('a 200 with a malformed body (missing expiresAt) throws '
        'ServerException instead of an untyped parse crash', () async {
      final adapter = _FakeAdapter(
        (_) async => (200, <String, dynamic>{'accessToken': 'a'}),
      );
      final api = _buildApi(adapter);

      AppException? thrown;
      try {
        await api.submit2fa(
          identifier: 'coach1',
          password: 'secret',
          code: '123456',
        );
      } on AppException catch (e) {
        thrown = e;
      }

      expect(thrown, isA<ServerException>());
    });
  });

  group('AuthApi.logout', () {
    test(
      'POSTs /auth/customer-account/logout with the refresh token and returns',
      () async {
        final adapter = _FakeAdapter(
          (_) async => (204, const <String, dynamic>{}),
        );
        final api = _buildApi(adapter);

        await api.logout('refresh-abc');

        expect(adapter.requests.single.path, '/auth/customer-account/logout');
        expect(adapter.requests.single.data, {'refreshToken': 'refresh-abc'});
        expect(adapter.requests.single.extra['customerSessionRequest'], isTrue);
        final headers = adapter.requests.single.headers;
        expect(headers['X-Request-Timestamp'], matches(r'^[0-9]{13}$'));
        expect(
          headers['X-Request-Nonce'],
          matches(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
          ),
        );
        await api.logout('refresh-abc');
        expect(
          adapter.requests.last.headers['X-Request-Nonce'],
          isNot(headers['X-Request-Nonce']),
        );
      },
    );

    test(
      'a 401 during logout still surfaces as UnauthorizedException',
      () async {
        final adapter = _FakeAdapter(
          (_) async => (
            401,
            {
              'statusCode': 401,
              'errorCode': 'SESSION_EXPIRED',
              'message': 'Session expired',
            },
          ),
        );
        final api = _buildApi(adapter);

        AppException? thrown;
        try {
          await api.logout('dead-token');
        } on AppException catch (e) {
          thrown = e;
        }

        expect(thrown, isA<UnauthorizedException>());
        expect(thrown!.code, 'SESSION_EXPIRED');
      },
    );
  });
}
