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
      'a 2FA-required response carries requires2fa=true, empty tokens, and '
      'twoFactorPendingToken',
      () async {
        final adapter = _FakeAdapter(
          (_) async => (
            200,
            {
              ..._successBody,
              'requires2FA': true,
              'twoFactorPendingToken': 'pending-ticket-xyz',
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
        expect(response.twoFactorPendingToken, 'pending-ticket-xyz');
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
    test('POSTs /auth/user/2fa/verify with twoFactorPendingToken and code '
        '(zero plaintext password resubmitted)', () async {
      final adapter = _FakeAdapter((_) async => (200, _successBody));
      final api = _buildApi(adapter);

      final response = await api.submit2fa(
        twoFactorPendingToken: 'pending-ticket-xyz',
        code: '123456',
      );

      expect(adapter.requests.single.path, '/auth/user/2fa/verify');
      expect(adapter.requests.single.data, {
        'twoFactorPendingToken': 'pending-ticket-xyz',
        'code': '123456',
      });
      expect(
        (adapter.requests.single.data as Map).containsKey('password'),
        isFalse,
      );
      expect(response.accessToken, 'access-abc');
    });

    // Real codes from Core.Application/Localization/ErrorCodes.cs (verified
    // against VerifyUser2FACommandHandler.cs, which returns Error.Validation
    // -- 422 -- for all three): TwoFactorInvalidCode = "2FA_INVALID_CODE"
    // (line 193), TwoFactorCodeAlreadyUsed = "2FA_CODE_ALREADY_USED" (line
    // 202), TwoFactorNotEnabled = "2FA_NOT_ENABLED" (line 187).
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
          twoFactorPendingToken: 'pending-ticket-xyz',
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
          twoFactorPendingToken: 'pending-ticket-xyz',
          code: '123456',
        );
      } on AppException catch (e) {
        thrown = e;
      }

      expect(thrown, isA<ValidationException>());
      expect(thrown!.code, '2FA_CODE_ALREADY_USED');
    });

    test(
      '2FA_NOT_ENABLED throws when the account\'s 2FA was disabled between '
      'the initial login and this call (VerifyUser2FACommandHandler.cs:64-71)',
      () async {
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
            twoFactorPendingToken: 'pending-ticket-xyz',
            code: '123456',
          );
        } on AppException catch (e) {
          thrown = e;
        }

        expect(thrown, isA<ValidationException>());
        expect(thrown!.code, '2FA_NOT_ENABLED');
      },
    );

    test('a 200 with a malformed body (missing expiresAt) throws '
        'ServerException instead of an untyped parse crash', () async {
      final adapter = _FakeAdapter(
        (_) async => (200, <String, dynamic>{'accessToken': 'a'}),
      );
      final api = _buildApi(adapter);

      AppException? thrown;
      try {
        await api.submit2fa(
          twoFactorPendingToken: 'pending-ticket-xyz',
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

  group('AuthApi password & MFA onboarding endpoints', () {
    test(
      'getPasswordPolicy GETs /auth/user/password-policy with optional tenant '
      'query params',
      () async {
        final adapter = _FakeAdapter(
          (_) async => (
            200,
            {
              'minLength': 10,
              'maxLength': 128,
              'requireUppercase': true,
              'requireLowercase': true,
              'requireDigit': true,
              'requireSpecial': true,
              'expiryDays': 90,
              'historyCount': 5,
              'checkBreachedPasswords': true,
            },
          ),
        );
        final api = _buildApi(adapter);

        final policy = await api.getPasswordPolicy(tenantCode: 'ahly');

        expect(adapter.requests.single.method, 'GET');
        expect(adapter.requests.single.path, '/auth/user/password-policy');
        expect(adapter.requests.single.queryParameters, {'tenantCode': 'ahly'});
        expect(policy.minLength, 10);
        expect(policy.requireLowercase, isTrue);
        expect(policy.requireDigit, isTrue);
      },
    );

    test('requestPasswordReset POSTs /auth/user/request-password-reset', () async {
      final adapter = _FakeAdapter(
        (_) async => (202, {'message': 'If that email exists, a code was sent'}),
      );
      final api = _buildApi(adapter);

      await api.requestPasswordReset(email: 'coach@scripe.app');

      expect(adapter.requests.single.method, 'POST');
      expect(adapter.requests.single.path, '/auth/user/request-password-reset');
      expect(adapter.requests.single.data, {'email': 'coach@scripe.app'});
    });

    test('resetPassword POSTs /auth/user/reset-password', () async {
      final adapter = _FakeAdapter(
        (_) async => (204, const <String, dynamic>{}),
      );
      final api = _buildApi(adapter);

      await api.resetPassword(
        email: 'coach@scripe.app',
        code: '123456',
        newPassword: 'Coach#2026!',
      );

      expect(adapter.requests.single.method, 'POST');
      expect(adapter.requests.single.path, '/auth/user/reset-password');
      expect(adapter.requests.single.data, {
        'email': 'coach@scripe.app',
        'code': '123456',
        'newPassword': 'Coach#2026!',
      });
    });

    test(
      'changePassword POSTs /auth/user/change-password and returns rotated '
      'LoginResponse',
      () async {
        final adapter = _FakeAdapter((_) async => (200, _successBody));
        final api = _buildApi(adapter);

        final response = await api.changePassword(
          currentPassword: 'old',
          newPassword: 'new',
          twoFactorCode: '123456',
          refreshToken: 'refresh-1',
        );

        expect(adapter.requests.single.path, '/auth/user/change-password');
        expect(adapter.requests.single.data, {
          'currentPassword': 'old',
          'newPassword': 'new',
          'twoFactorCode': '123456',
          'refreshToken': 'refresh-1',
        });
        expect(response.accessToken, 'access-abc');
      },
    );

    test(
      'forceChangePassword POSTs /auth/user/force-change-password and returns '
      'LoginResponse',
      () async {
        final adapter = _FakeAdapter(
          (_) async => (
            200,
            {..._successBody, 'requireMfaEnrollment': true},
          ),
        );
        final api = _buildApi(adapter);

        final response = await api.forceChangePassword(
          newPassword: 'New#Password1',
          confirmPassword: 'New#Password1',
          refreshToken: 'restricted-refresh',
        );

        expect(
          adapter.requests.single.path,
          '/auth/user/force-change-password',
        );
        expect(adapter.requests.single.data, {
          'newPassword': 'New#Password1',
          'confirmPassword': 'New#Password1',
          'refreshToken': 'restricted-refresh',
        });
        expect(response.requireMfaEnrollment, isTrue);
      },
    );

    test('enable2fa POSTs /auth/user/2fa/enable', () async {
      final adapter = _FakeAdapter(
        (_) async => (
          200,
          {
            'qrCodeDataUri': 'data:image/png;base64,AAA',
            'manualEntryKey': 'SECRETKEY123',
            'backupCodes': ['CODE-1', 'CODE-2'],
          },
        ),
      );
      final api = _buildApi(adapter);

      final result = await api.enable2fa();

      expect(adapter.requests.single.path, '/auth/user/2fa/enable');
      expect(result.qrCodeDataUri, 'data:image/png;base64,AAA');
      expect(result.manualEntryKey, 'SECRETKEY123');
      expect(result.backupCodes, ['CODE-1', 'CODE-2']);
    });

    test('confirm2fa POSTs /auth/user/2fa/confirm', () async {
      final adapter = _FakeAdapter(
        (_) async => (
          200,
          {'message': '2FA enabled successfully', 'refreshRequired': true},
        ),
      );
      final api = _buildApi(adapter);

      final result = await api.confirm2fa(code: '654321');

      expect(adapter.requests.single.path, '/auth/user/2fa/confirm');
      expect(adapter.requests.single.data, {'code': '654321'});
      expect(result.refreshRequired, isTrue);
    });
  });
}
