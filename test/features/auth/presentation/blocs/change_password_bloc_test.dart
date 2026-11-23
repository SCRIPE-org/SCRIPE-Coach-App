import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scripe_coach/core/auth/token_vault.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/features/auth/data/auth_api.dart';
import 'package:scripe_coach/features/auth/data/models/login_response.dart';
import 'package:scripe_coach/features/auth/data/models/password_policy.dart';
import 'package:scripe_coach/features/auth/presentation/blocs/change_password_bloc.dart';

class MockAuthApi extends Mock implements AuthApi {}

class MockTokenVault extends Mock implements TokenVault {}

void main() {
  late MockAuthApi authApi;
  late MockTokenVault tokenVault;
  late List<LoginResponse> rotatedResponses;

  const samplePolicy = PasswordPolicy(
    minLength: 8,
    maxLength: 128,
    requireUppercase: true,
    requireLowercase: true,
    requireDigit: true,
    requireSpecial: true,
  );

  final rotatedTokens = LoginResponse(
    accessToken: 'rotated-access',
    refreshToken: 'rotated-refresh',
    accessExpiresAt: DateTime.utc(2027),
  );

  setUp(() {
    authApi = MockAuthApi();
    tokenVault = MockTokenVault();
    rotatedResponses = <LoginResponse>[];
    when(() => tokenVault.readSession()).thenAnswer(
      (_) async => SessionTokens(
        accessToken: 'current-access',
        refreshToken: 'current-refresh',
        accessExpiresAt: DateTime.utc(2027),
      ),
    );
  });

  ChangePasswordBloc buildBloc() => ChangePasswordBloc(
    authApi: authApi,
    tokenVault: tokenVault,
    onTokensRotated: rotatedResponses.add,
  );

  group('ChangePasswordBloc', () {
    blocTest<ChangePasswordBloc, ChangePasswordState>(
      'loads active password policy for authenticated coach',
      setUp: () {
        when(
          () => authApi.getPasswordPolicy(),
        ).thenAnswer((_) async => samplePolicy);
      },
      build: buildBloc,
      act: (bloc) => bloc.add(const ChangePasswordPolicyRequested()),
      expect: () => const [
        ChangePasswordState(isLoadingPolicy: true),
        ChangePasswordState(policy: samplePolicy, isLoadingPolicy: false),
      ],
    );

    blocTest<ChangePasswordBloc, ChangePasswordState>(
      'rejects password policy violation locally without sending HTTP call',
      build: buildBloc,
      seed: () => const ChangePasswordState(policy: samplePolicy),
      act: (bloc) => bloc.add(
        const ChangePasswordSubmitted(
          currentPassword: 'Old#Password1',
          newPassword: 'short',
          confirmPassword: 'short',
        ),
      ),
      expect: () => const [
        ChangePasswordState(
          policy: samplePolicy,
          error: ValidationException(
            fieldErrors: {},
            code: 'PASSWORD_POLICY_NOT_MET',
          ),
        ),
      ],
      verify: (_) {
        verifyNever(
          () => authApi.changePassword(
            currentPassword: any(named: 'currentPassword'),
            newPassword: any(named: 'newPassword'),
            twoFactorCode: any(named: 'twoFactorCode'),
            refreshToken: any(named: 'refreshToken'),
          ),
        );
      },
    );

    blocTest<ChangePasswordBloc, ChangePasswordState>(
      'calls changePassword with stored refreshToken and notifies '
      'onTokensRotated on success',
      setUp: () {
        when(
          () => authApi.changePassword(
            currentPassword: 'Old#Password1',
            newPassword: 'New#Password2',
            twoFactorCode: '123456',
            refreshToken: 'current-refresh',
          ),
        ).thenAnswer((_) async => rotatedTokens);
      },
      build: buildBloc,
      seed: () => const ChangePasswordState(policy: samplePolicy),
      act: (bloc) => bloc.add(
        const ChangePasswordSubmitted(
          currentPassword: 'Old#Password1',
          newPassword: 'New#Password2',
          confirmPassword: 'New#Password2',
          twoFactorCode: ' 123456 ',
        ),
      ),
      expect: () => const [
        ChangePasswordState(policy: samplePolicy, isSubmitting: true),
        ChangePasswordState(
          policy: samplePolicy,
          isSubmitting: false,
          isSuccess: true,
        ),
      ],
      verify: (_) {
        expect(rotatedResponses, [rotatedTokens]);
      },
    );
  });
}
