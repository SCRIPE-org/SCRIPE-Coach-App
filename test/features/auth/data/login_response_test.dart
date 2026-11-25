import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/features/auth/data/models/login_request.dart';
import 'package:scripe_coach/features/auth/data/models/login_response.dart';

/// Captured-shape fixtures for `Identity.Application.DTOs.Auth.TokenResponse`
/// (`SCRIPE-Backend/src/Modules/Identity/Identity.Application/DTOs/Auth/TokenResponse.cs`),
/// as actually returned by `POST /auth/user/login`
/// (`UserAuthController.cs:39-58`) once serialized through the API's camelCase
/// `JsonSerializerOptions` (`ServiceExtensions.cs`) with
/// `AppJsonContext`'s `DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull`
/// (`AppJsonContext.cs:18-21`) -- every null reference-typed property
/// (subscriptionStatus, gracePhase, availableWorkspaces, ...) is *absent*
/// from the body entirely rather than present as JSON `null`, and every
/// non-null default bool/string (requires2FA, mustChangePassword,
/// defaultRedirectPath, ...) is always present even at its default value.
///
/// This is what `UserLoginCommandHandler.Handle` (Handler.cs:128-133) emits
/// on a normal successful coach login: only the token trio,
/// `requiresWorkspaceSelection`/`mustChangePassword` present-but-false
/// (never set true anywhere in the coach login path), and no
/// subscription/workspace data at all.
const _successBody = <String, dynamic>{
  'accessToken': 'eyJhbGciOiJIUzI1NiJ9.access.token',
  'refreshToken': 'a1b2c3d4-refresh-token',
  'expiresAt': '2026-08-17T11:00:00.000Z',
  'requires2FA': false,
  'staySignedIn': false,
  'mustChangePassword': false,
  'requiresWorkspaceSelection': false,
  'defaultRedirectPath': '/',
};

/// The 2FA-challenge shape `UserLoginCommandHandler.Handle` returns
/// (Handler.cs:97-104) when `user.IsTwoFactorEnabled`: empty (not null,
/// not omitted -- `TokenResponse.AccessToken`/`RefreshToken` are
/// non-nullable `string`) token fields and `requires2FA: true`.
const _requires2faBody = <String, dynamic>{
  'accessToken': '',
  'refreshToken': '',
  'expiresAt': '2026-08-17T10:00:00.000Z',
  'requires2FA': true,
  'twoFactorPendingToken': 'pending-2fa-ticket-123',
  'staySignedIn': false,
  'mustChangePassword': false,
  'requireMfaEnrollment': false,
  'requiresWorkspaceSelection': false,
  'defaultRedirectPath': '/',
};

void main() {
  group('LoginResponse.fromJson', () {
    test('parses a successful login body', () {
      final response = LoginResponse.fromJson(_successBody);

      expect(response.accessToken, 'eyJhbGciOiJIUzI1NiJ9.access.token');
      expect(response.refreshToken, 'a1b2c3d4-refresh-token');
      expect(
        response.accessExpiresAt,
        DateTime.parse('2026-08-17T11:00:00.000Z'),
      );
      expect(response.requires2fa, isFalse);
      expect(response.twoFactorPendingToken, isNull);
      expect(response.staySignedIn, isFalse);
      expect(response.mustChangePassword, isFalse);
      expect(response.requireMfaEnrollment, isFalse);
      expect(response.subscriptionStatus, isNull);
      expect(response.gracePhase, isNull);
      expect(response.requiresWorkspaceSelection, isFalse);
      expect(response.availableWorkspaces, isEmpty);
    });

    test(
      'parses the 2FA-challenge body (empty tokens + twoFactorPendingToken)',
      () {
        final response = LoginResponse.fromJson(_requires2faBody);

        expect(response.accessToken, isEmpty);
        expect(response.refreshToken, isEmpty);
        expect(response.requires2fa, isTrue);
        expect(response.twoFactorPendingToken, 'pending-2fa-ticket-123');
      },
    );

    test(
      'parses requireMfaEnrollment and mustChangePassword flags cleanly',
      () {
        final response = LoginResponse.fromJson({
          ..._successBody,
          'mustChangePassword': true,
          'requireMfaEnrollment': true,
        });

        expect(response.mustChangePassword, isTrue);
        expect(response.requireMfaEnrollment, isTrue);
      },
    );

    test('round-trips through toJson back to the fields that matter', () {
      final response = LoginResponse.fromJson(_successBody);
      final roundTripped = LoginResponse.fromJson(response.toJson());

      expect(roundTripped.accessToken, response.accessToken);
      expect(roundTripped.refreshToken, response.refreshToken);
      expect(roundTripped.accessExpiresAt, response.accessExpiresAt);
      expect(roundTripped.requires2fa, response.requires2fa);
    });

    test('defaults availableWorkspaces to an empty list when the key is '
        'absent (real coach responses never send it -- WhenWritingNull '
        'omits it since AvailableWorkspaces defaults to null)', () {
      final response = LoginResponse.fromJson(_successBody);
      expect(response.availableWorkspaces, const <WorkspaceSummary>[]);
    });

    test('parses availableWorkspaces from WorkspaceChoiceDto field names '
        '(tenantId/tenantName -- WorkspaceChoiceDto.cs:53-58) when present, '
        'even though no coach code path populates this today', () {
      final body = {
        ..._successBody,
        'requiresWorkspaceSelection': true,
        'availableWorkspaces': [
          {
            'tenantId': 'enc-tenant-1',
            'tenantCode': 'acme',
            'tenantName': 'Acme Academy',
            'isPlatformAdmin': false,
            'isActivated': true,
            'isDisabled': false,
            'isLocked': false,
          },
        ],
      };

      final response = LoginResponse.fromJson(body);
      expect(response.requiresWorkspaceSelection, isTrue);
      expect(response.availableWorkspaces, hasLength(1));
      expect(response.availableWorkspaces.single.id, 'enc-tenant-1');
      expect(response.availableWorkspaces.single.name, 'Acme Academy');
      expect(response.availableWorkspaces.single.isLocked, isFalse);
      expect(response.availableWorkspaces.single.isDisabled, isFalse);
    });
  });

  group('LoginRequest.toJson', () {
    test('serializes to the real LoginRequest shape (LoginRequest.cs:8-12): '
        'username/password/deviceInfo, no deviceId/deviceName split', () {
      const request = LoginRequest(
        username: 'coach@example.com',
        password: 's3cret!',
        deviceInfo: 'iOS 18 - iPhone 15 Pro',
      );

      expect(request.toJson(), {
        'username': 'coach@example.com',
        'password': 's3cret!',
        'deviceInfo': 'iOS 18 - iPhone 15 Pro',
      });
    });

    test('deviceInfo is optional (backend field is nullable string?)', () {
      const request = LoginRequest(
        username: 'coach@example.com',
        password: 's3cret!',
      );

      expect(request.toJson()['deviceInfo'], isNull);
    });
  });
}
