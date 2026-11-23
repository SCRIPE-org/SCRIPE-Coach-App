import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/auth/auth_state.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/router/auth_redirect.dart';

/// Table-driven coverage of [authRedirect] over every real [AuthState]
/// branch (all 7 -- see `AuthState`'s doc comment: sealed, exhaustive) times
/// every route the app declares. Pure function, no widget pumping needed.
void main() {
  const allLocations = [
    splashPath,
    loginPath,
    login2faPath,
    forgotPasswordPath,
    forceChangePasswordPath,
    mfaEnrollPath,
    lockedPath,
    homePath,
    settingsPath,
    changePasswordPath,
  ];

  group('AuthUnknown -- always /splash except when already there', () {
    for (final location in allLocations) {
      test('at $location', () {
        final result = authRedirect(
          state: const AuthUnknown(),
          location: location,
        );
        expect(result, location == splashPath ? isNull : splashPath);
      });
    }
  });

  group('Unauthenticated -- allows /login and /login/forgot-password; '
      'redirects everything else to /login', () {
    for (final location in allLocations) {
      final allowed = location == loginPath || location == forgotPasswordPath;
      test('at $location (no error)', () {
        final result = authRedirect(
          state: const Unauthenticated(),
          location: location,
        );
        expect(result, allowed ? isNull : loginPath);
      });

      test('at $location (with error) -- error does not change routing', () {
        final result = authRedirect(
          state: const Unauthenticated(
            error: UnauthorizedException(code: 'AUTH_INVALID_CREDENTIALS'),
          ),
          location: location,
        );
        expect(result, allowed ? isNull : loginPath);
      });
    }
  });

  group('Authenticating -- transient overlay on the login/2fa screen, never '
      'forces a redirect on its own', () {
    for (final location in allLocations) {
      test('at $location', () {
        final result = authRedirect(
          state: const Authenticating(),
          location: location,
        );
        expect(result, isNull);
      });
    }
  });

  group('Requires2FA -- always /login/2fa except when already there', () {
    for (final location in allLocations) {
      test('at $location (no error)', () {
        final result = authRedirect(
          state: const Requires2FA(twoFactorPendingToken: 'pending-token'),
          location: location,
        );
        expect(result, location == login2faPath ? isNull : login2faPath);
      });

      test('at $location (with error) -- error does not change routing', () {
        final result = authRedirect(
          state: const Requires2FA(
            twoFactorPendingToken: 'pending-token',
            error: UnauthorizedException(code: '2FA_INVALID_CODE'),
          ),
          location: location,
        );
        expect(result, location == login2faPath ? isNull : login2faPath);
      });
    }
  });

  group('Authenticated -- bounced off /login* and /splash to /home, left alone '
      'everywhere else (including /locked, which is a separate, narrower '
      "guard layered on top of an authenticated session -- not this "
      "function's concern)", () {
    final expected = {
      splashPath: homePath,
      loginPath: homePath,
      login2faPath: homePath,
      forgotPasswordPath: homePath,
      forceChangePasswordPath: homePath,
      mfaEnrollPath: homePath,
      lockedPath: null,
      homePath: null,
      settingsPath: null,
      changePasswordPath: null,
    };

    for (final location in allLocations) {
      test('at $location', () {
        final result = authRedirect(
          state: const Authenticated(),
          location: location,
        );
        expect(result, expected[location]);
      });
    }

    test('a nested/unknown /login-prefixed path is still bounced home', () {
      final result = authRedirect(
        state: const Authenticated(),
        location: '/login/whatever',
      );
      expect(result, homePath);
    });
  });

  group('MustChangePassword -- isolated to /login/force-change-password', () {
    for (final location in allLocations) {
      test('at $location', () {
        final result = authRedirect(
          state: const MustChangePassword(),
          location: location,
        );
        expect(
          result,
          location == forceChangePasswordPath
              ? isNull
              : forceChangePasswordPath,
        );
      });
    }
  });

  group('RequiresMfaEnrollment -- isolated to /login/mfa-enroll', () {
    for (final location in allLocations) {
      test('at $location', () {
        final result = authRedirect(
          state: const RequiresMfaEnrollment(),
          location: location,
        );
        expect(result, location == mfaEnrollPath ? isNull : mfaEnrollPath);
      });
    }
  });
}
