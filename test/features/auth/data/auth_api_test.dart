import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/network/api_client.dart';
import 'package:scripe_coach/features/auth/data/auth_api.dart';
import 'package:scripe_coach/features/auth/data/models/login_request.dart';

/// Records every request it sees and answers with a canned status/body --
/// same shape as the fake adapter in `refresh_interceptor_test.dart`, kept
/// local per this file's existing convention (`MockTokenVault` etc. are
/// duplicated per test file across this suite rather than shared).
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this._handler);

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
  group('AuthApi.login', () {
    test('POSTs /auth/user/login with the LoginRequest shape and parses the '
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
      expect(adapter.requests.single.path, '/auth/user/login');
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
  });

  group('AuthApi.submit2fa', () {
    test('POSTs /auth/user/2fa/verify with identifier/password/code', () async {
      final adapter = _FakeAdapter((_) async => (200, _successBody));
      final api = _buildApi(adapter);

      final response = await api.submit2fa(
        identifier: 'coach1',
        password: 'secret',
        code: '123456',
      );

      expect(adapter.requests.single.path, '/auth/user/2fa/verify');
      expect(adapter.requests.single.data, {
        'identifier': 'coach1',
        'password': 'secret',
        'code': '123456',
      });
      expect(response.accessToken, 'access-abc');
    });

    test('an invalid code throws with the backend errorCode', () async {
      final adapter = _FakeAdapter(
        (_) async => (
          422,
          {
            'statusCode': 422,
            'errorCode': 'TWO_FACTOR_INVALID_CODE',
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
      expect(thrown!.code, 'TWO_FACTOR_INVALID_CODE');
    });
  });

  group('AuthApi.logout', () {
    test(
      'POSTs /auth/user/logout with the refresh token and returns',
      () async {
        final adapter = _FakeAdapter(
          (_) async => (204, const <String, dynamic>{}),
        );
        final api = _buildApi(adapter);

        await api.logout('refresh-abc');

        expect(adapter.requests.single.path, '/auth/user/logout');
        expect(adapter.requests.single.data, {'refreshToken': 'refresh-abc'});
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
