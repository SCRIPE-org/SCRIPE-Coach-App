import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/features/auth/data/auth_api.dart';
import 'package:scripe_coach/features/auth/data/models/password_policy.dart';
import 'package:scripe_coach/features/auth/presentation/blocs/password_recovery_bloc.dart';

class MockAuthApi extends Mock implements AuthApi {}

void main() {
  late MockAuthApi authApi;

  const samplePolicy = PasswordPolicy(
    minLength: 8,
    maxLength: 128,
    requireUppercase: true,
    requireLowercase: true,
    requireDigit: true,
    requireSpecial: true,
  );

  setUp(() {
    authApi = MockAuthApi();
  });

  group('PasswordRecoveryBloc', () {
    blocTest<PasswordRecoveryBloc, PasswordRecoveryState>(
      'requests reset OTP and loads dynamic backend password policy',
      setUp: () {
        when(
          () => authApi.requestPasswordReset(email: 'coach@scripe.app'),
        ).thenAnswer((_) async {});
        when(
          () => authApi.getPasswordPolicy(tenantCode: null),
        ).thenAnswer((_) async => samplePolicy);
      },
      build: () => PasswordRecoveryBloc(authApi: authApi),
      act: (bloc) => bloc.add(
        const PasswordResetOtpRequested(email: '  coach@scripe.app  '),
      ),
      expect: () => const [
        PasswordRecoveryEmailStep(isSubmitting: true),
        PasswordRecoveryOtpStep(
          email: 'coach@scripe.app',
          isLoadingPolicy: true,
        ),
        PasswordRecoveryOtpStep(
          email: 'coach@scripe.app',
          policy: samplePolicy,
          isLoadingPolicy: false,
        ),
      ],
    );

    blocTest<PasswordRecoveryBloc, PasswordRecoveryState>(
      'blocks weak password locally without hitting resetPassword (prevents '
      'premature OTP attempts)',
      build: () => PasswordRecoveryBloc(authApi: authApi),
      seed: () => const PasswordRecoveryOtpStep(
        email: 'coach@scripe.app',
        policy: samplePolicy,
      ),
      act: (bloc) => bloc.add(
        const PasswordResetSubmitted(
          email: 'coach@scripe.app',
          code: '123456',
          newPassword: 'weak',
          confirmPassword: 'weak',
        ),
      ),
      expect: () => const [
        PasswordRecoveryOtpStep(
          email: 'coach@scripe.app',
          policy: samplePolicy,
          error: ValidationException(
            fieldErrors: {},
            code: 'PASSWORD_POLICY_NOT_MET',
          ),
        ),
      ],
      verify: (_) {
        verifyNever(
          () => authApi.resetPassword(
            email: any(named: 'email'),
            code: any(named: 'code'),
            newPassword: any(named: 'newPassword'),
          ),
        );
      },
    );

    blocTest<PasswordRecoveryBloc, PasswordRecoveryState>(
      'preserves email, policy, and OTP step when backend returns 422',
      setUp: () {
        when(
          () => authApi.resetPassword(
            email: 'coach@scripe.app',
            code: '123456',
            newPassword: 'Valid#Password1',
          ),
        ).thenThrow(
          const ValidationException(
            code: 'PASSWORD_BREACHED',
            fieldErrors: {
              '_general': ['Password appears in a known breach.'],
            },
          ),
        );
      },
      build: () => PasswordRecoveryBloc(authApi: authApi),
      seed: () => const PasswordRecoveryOtpStep(
        email: 'coach@scripe.app',
        policy: samplePolicy,
      ),
      act: (bloc) => bloc.add(
        const PasswordResetSubmitted(
          email: 'coach@scripe.app',
          code: '123456',
          newPassword: 'Valid#Password1',
          confirmPassword: 'Valid#Password1',
        ),
      ),
      expect: () => const [
        PasswordRecoveryOtpStep(
          email: 'coach@scripe.app',
          policy: samplePolicy,
          isSubmitting: true,
        ),
        PasswordRecoveryOtpStep(
          email: 'coach@scripe.app',
          policy: samplePolicy,
          isSubmitting: false,
          error: ValidationException(
            code: 'PASSWORD_BREACHED',
            fieldErrors: {
              '_general': ['Password appears in a known breach.'],
            },
          ),
        ),
      ],
    );

    blocTest<PasswordRecoveryBloc, PasswordRecoveryState>(
      'transitions to PasswordRecoverySuccess when resetPassword succeeds',
      setUp: () {
        when(
          () => authApi.resetPassword(
            email: 'coach@scripe.app',
            code: '654321',
            newPassword: 'Valid#Password1',
          ),
        ).thenAnswer((_) async {});
      },
      build: () => PasswordRecoveryBloc(authApi: authApi),
      seed: () => const PasswordRecoveryOtpStep(
        email: 'coach@scripe.app',
        policy: samplePolicy,
      ),
      act: (bloc) => bloc.add(
        const PasswordResetSubmitted(
          email: 'coach@scripe.app',
          code: '654321',
          newPassword: 'Valid#Password1',
          confirmPassword: 'Valid#Password1',
        ),
      ),
      expect: () => const [
        PasswordRecoveryOtpStep(
          email: 'coach@scripe.app',
          policy: samplePolicy,
          isSubmitting: true,
        ),
        PasswordRecoverySuccess(email: 'coach@scripe.app'),
      ],
    );
  });
}
