import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';
import 'package:scripe_coach/features/auth/presentation/auth_error_messages.dart';

void main() {
  late AppLocalizations l10n;

  Future<AppLocalizations> pumpLocalizations(WidgetTester tester) async {
    late BuildContext capturedContext;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            capturedContext = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return AppLocalizations.of(capturedContext)!;
  }

  group('authErrorMessage -- known backend codes', () {
    testWidgets('AUTH_INVALID_CREDENTIALS -> the invalid-credentials string', (
      tester,
    ) async {
      l10n = await pumpLocalizations(tester);
      const error = UnauthorizedException(code: 'AUTH_INVALID_CREDENTIALS');
      expect(authErrorMessage(l10n, error), l10n.errorAuthInvalidCredentials);
    });

    testWidgets('AUTH_ACCOUNT_LOCKED -> the account-locked string', (
      tester,
    ) async {
      l10n = await pumpLocalizations(tester);
      const error = UnauthorizedException(code: 'AUTH_ACCOUNT_LOCKED');
      expect(authErrorMessage(l10n, error), l10n.errorAuthAccountLocked);
    });

    testWidgets('AUTH_ACCOUNT_DEACTIVATED -> the account-deactivated string', (
      tester,
    ) async {
      l10n = await pumpLocalizations(tester);
      const error = UnauthorizedException(code: 'AUTH_ACCOUNT_DEACTIVATED');
      expect(authErrorMessage(l10n, error), l10n.errorAuthAccountDeactivated);
    });

    testWidgets('2FA_INVALID_CODE -> the invalid-code string', (tester) async {
      l10n = await pumpLocalizations(tester);
      const error = ValidationException(
        fieldErrors: {},
        code: '2FA_INVALID_CODE',
      );
      expect(authErrorMessage(l10n, error), l10n.errorTwoFactorInvalidCode);
    });

    testWidgets('2FA_CODE_ALREADY_USED -> the already-used string', (
      tester,
    ) async {
      l10n = await pumpLocalizations(tester);
      const error = ValidationException(
        fieldErrors: {},
        code: '2FA_CODE_ALREADY_USED',
      );
      expect(authErrorMessage(l10n, error), l10n.errorTwoFactorCodeAlreadyUsed);
    });

    testWidgets('2FA_NOT_ENABLED -> the not-enabled string', (tester) async {
      l10n = await pumpLocalizations(tester);
      const error = ValidationException(
        fieldErrors: {},
        code: '2FA_NOT_ENABLED',
      );
      expect(authErrorMessage(l10n, error), l10n.errorTwoFactorNotEnabled);
    });

    testWidgets('SESSION_REVOKED -> the session-revoked string', (
      tester,
    ) async {
      l10n = await pumpLocalizations(tester);
      const error = UnauthorizedException(code: 'SESSION_REVOKED');
      expect(authErrorMessage(l10n, error), l10n.errorSessionRevoked);
    });

    testWidgets('OFFLINE_LEASE_EXPIRED -> the offline-lease-expired string', (
      tester,
    ) async {
      l10n = await pumpLocalizations(tester);
      const error = UnauthorizedException(code: 'OFFLINE_LEASE_EXPIRED');
      expect(authErrorMessage(l10n, error), l10n.errorOfflineLeaseExpired);
    });

    testWidgets('password and onboarding codes resolve cleanly', (
      tester,
    ) async {
      l10n = await pumpLocalizations(tester);
      expect(
        authErrorMessage(
          l10n,
          const ValidationException(fieldErrors: {}, code: 'PASSWORD_MISMATCH'),
        ),
        l10n.errorPasswordMismatch,
      );
      expect(
        authErrorMessage(
          l10n,
          const ValidationException(
            fieldErrors: {},
            code: 'PASSWORD_POLICY_NOT_MET',
          ),
        ),
        l10n.errorPasswordPolicyNotMet,
      );
      expect(
        authErrorMessage(
          l10n,
          const ValidationException(
            fieldErrors: {},
            code: 'OTP_INVALID_OR_EXPIRED',
          ),
        ),
        l10n.errorOtpInvalidOrExpired,
      );
      expect(
        authErrorMessage(
          l10n,
          const ForbiddenException(code: 'MUST_CHANGE_PASSWORD'),
        ),
        l10n.errorMustChangePassword,
      );
      expect(
        authErrorMessage(
          l10n,
          const ForbiddenException(code: 'MFA_ENROLLMENT_REQUIRED'),
        ),
        l10n.errorMfaEnrollmentRequired,
      );
    });
  });

  group(
    'authErrorMessage -- fallback by exception type (no matching code)',
    () {
      testWidgets('NetworkException -> errorNetwork', (tester) async {
        l10n = await pumpLocalizations(tester);
        expect(
          authErrorMessage(l10n, const NetworkException()),
          l10n.errorNetwork,
        );
      });

      testWidgets('TimeoutException -> errorTimeout', (tester) async {
        l10n = await pumpLocalizations(tester);
        expect(
          authErrorMessage(l10n, const TimeoutException()),
          l10n.errorTimeout,
        );
      });

      testWidgets('ServerException -> errorServer', (tester) async {
        l10n = await pumpLocalizations(tester);
        expect(
          authErrorMessage(l10n, const ServerException()),
          l10n.errorServer,
        );
      });

      testWidgets(
        'ValidationException with an unrecognized code -> errorValidation',
        (tester) async {
          l10n = await pumpLocalizations(tester);
          const error = ValidationException(
            fieldErrors: {},
            code: 'SOME_OTHER_CODE',
          );
          expect(authErrorMessage(l10n, error), l10n.errorValidation);
        },
      );

      testWidgets('UnauthorizedException with no code -> errorUnknown', (
        tester,
      ) async {
        l10n = await pumpLocalizations(tester);
        expect(
          authErrorMessage(l10n, const UnauthorizedException()),
          l10n.errorUnknown,
        );
      });

      testWidgets('StorageException -> errorUnknown', (tester) async {
        l10n = await pumpLocalizations(tester);
        expect(
          authErrorMessage(l10n, const StorageException()),
          l10n.errorUnknown,
        );
      });
    },
  );
}
