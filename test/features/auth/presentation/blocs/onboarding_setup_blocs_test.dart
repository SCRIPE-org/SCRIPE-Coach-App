import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/features/auth/data/auth_api.dart';
import 'package:scripe_coach/features/auth/data/models/enable_two_factor_result.dart';
import 'package:scripe_coach/features/auth/data/models/password_policy.dart';
import 'package:scripe_coach/features/auth/presentation/blocs/mfa_setup_bloc.dart';
import 'package:scripe_coach/features/auth/presentation/blocs/password_policy_bloc.dart';

class MockAuthApi extends Mock implements AuthApi {}

void main() {
  late MockAuthApi authApi;

  setUp(() {
    authApi = MockAuthApi();
  });

  group('PasswordPolicyBloc', () {
    const policy = PasswordPolicy(minLength: 10);

    blocTest<PasswordPolicyBloc, PasswordPolicyState>(
      'emits loading then loaded when getPasswordPolicy succeeds',
      setUp: () {
        when(
          () => authApi.getPasswordPolicy(tenantCode: 'ahly'),
        ).thenAnswer((_) async => policy);
      },
      build: () => PasswordPolicyBloc(authApi: authApi),
      act: (bloc) =>
          bloc.add(const PasswordPolicyLoadRequested(tenantCode: 'ahly')),
      expect: () => const [
        PasswordPolicyLoading(),
        PasswordPolicyLoaded(policy),
      ],
    );

    blocTest<PasswordPolicyBloc, PasswordPolicyState>(
      'emits failure when getPasswordPolicy throws AppException',
      setUp: () {
        when(
          () => authApi.getPasswordPolicy(tenantCode: null),
        ).thenThrow(const NetworkException());
      },
      build: () => PasswordPolicyBloc(authApi: authApi),
      act: (bloc) => bloc.add(const PasswordPolicyLoadRequested()),
      expect: () => const [
        PasswordPolicyLoading(),
        PasswordPolicyLoadFailure(NetworkException()),
      ],
    );
  });

  group('MfaSetupBloc', () {
    const result = EnableTwoFactorResult(
      qrCodeDataUri: 'data:image/png;base64,AAA',
      manualEntryKey: 'SECRET123',
      backupCodes: ['BACKUP-1', 'BACKUP-2'],
    );

    blocTest<MfaSetupBloc, MfaSetupState>(
      'provisions authenticator secret and ignores duplicate requests once loaded',
      setUp: () {
        when(() => authApi.enable2fa()).thenAnswer((_) async => result);
      },
      build: () => MfaSetupBloc(authApi: authApi),
      act: (bloc) {
        bloc.add(const MfaSetupRequested());
        bloc.add(const MfaSetupRequested());
      },
      expect: () => const [
        MfaSetupLoading(),
        MfaSetupLoaded(result),
      ],
      verify: (_) {
        verify(() => authApi.enable2fa()).called(1);
      },
    );

    blocTest<MfaSetupBloc, MfaSetupState>(
      'emits MfaSetupFailure on error so the user can retry',
      setUp: () {
        when(() => authApi.enable2fa()).thenThrow(const ServerException());
      },
      build: () => MfaSetupBloc(authApi: authApi),
      act: (bloc) => bloc.add(const MfaSetupRequested()),
      expect: () => const [
        MfaSetupLoading(),
        MfaSetupFailure(ServerException()),
      ],
    );
  });
}
