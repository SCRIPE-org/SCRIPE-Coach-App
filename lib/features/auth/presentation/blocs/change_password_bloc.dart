import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/core/auth/safe_bloc.dart';
import 'package:scripe_coach/core/auth/token_vault.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/features/auth/data/auth_api.dart';
import 'package:scripe_coach/features/auth/data/models/login_response.dart';
import 'package:scripe_coach/features/auth/data/models/password_policy.dart';
import 'package:scripe_coach/features/auth/domain/password_policy_validator.dart';

/// Events handled by [ChangePasswordBloc].
sealed class ChangePasswordEvent extends Equatable {
  const ChangePasswordEvent();

  @override
  List<Object?> get props => const [];
}

/// Loads or refreshes the tenant's dynamic [PasswordPolicy].
final class ChangePasswordPolicyRequested extends ChangePasswordEvent {
  const ChangePasswordPolicyRequested();
}

/// Submits the authenticated password change form.
final class ChangePasswordSubmitted extends ChangePasswordEvent {
  const ChangePasswordSubmitted({
    required this.currentPassword,
    required this.newPassword,
    required this.confirmPassword,
    this.twoFactorCode,
  });

  final String currentPassword;
  final String newPassword;
  final String confirmPassword;
  final String? twoFactorCode;

  @override
  List<Object?> get props => [
    currentPassword,
    newPassword,
    confirmPassword,
    twoFactorCode,
  ];
}

/// Immutable state for [ChangePasswordBloc].
final class ChangePasswordState extends Equatable {
  const ChangePasswordState({
    this.policy,
    this.isLoadingPolicy = false,
    this.policyError,
    this.isSubmitting = false,
    this.error,
    this.isSuccess = false,
  });

  final PasswordPolicy? policy;
  final bool isLoadingPolicy;
  final AppException? policyError;
  final bool isSubmitting;
  final AppException? error;
  final bool isSuccess;

  ChangePasswordState copyWith({
    PasswordPolicy? policy,
    bool? isLoadingPolicy,
    AppException? policyError,
    bool clearPolicyError = false,
    bool? isSubmitting,
    AppException? error,
    bool clearError = false,
    bool? isSuccess,
  }) {
    return ChangePasswordState(
      policy: policy ?? this.policy,
      isLoadingPolicy: isLoadingPolicy ?? this.isLoadingPolicy,
      policyError: clearPolicyError ? null : (policyError ?? this.policyError),
      isSubmitting: isSubmitting ?? this.isSubmitting,
      error: clearError ? null : (error ?? this.error),
      isSuccess: isSuccess ?? this.isSuccess,
    );
  }

  @override
  List<Object?> get props => [
    policy,
    isLoadingPolicy,
    policyError,
    isSubmitting,
    error,
    isSuccess,
  ];
}

/// Owns authenticated change-password policy loading, client-side validation,
/// and in-place session rotation via `POST /auth/user/change-password`.
class ChangePasswordBloc
    extends SafeBloc<ChangePasswordEvent, ChangePasswordState> {
  ChangePasswordBloc({
    required this._authApi,
    required this._tokenVault,
    required this._onTokensRotated,
  }) : super(const ChangePasswordState()) {
    on<ChangePasswordPolicyRequested>(
      _onPolicyRequested,
      transformer: restartable(),
    );
    on<ChangePasswordSubmitted>(_onSubmitted, transformer: droppable());
  }

  final AuthApi _authApi;
  final TokenVault _tokenVault;
  final void Function(LoginResponse response) _onTokensRotated;

  Future<void> _onPolicyRequested(
    ChangePasswordPolicyRequested event,
    Emitter<ChangePasswordState> emit,
  ) async {
    emit(state.copyWith(isLoadingPolicy: true, clearPolicyError: true));
    try {
      final policy = await _authApi.getPasswordPolicy();
      emit(
        state.copyWith(
          policy: policy,
          isLoadingPolicy: false,
          clearPolicyError: true,
        ),
      );
    } on AppException catch (error) {
      emit(state.copyWith(isLoadingPolicy: false, policyError: error));
    }
  }

  Future<void> _onSubmitted(
    ChangePasswordSubmitted event,
    Emitter<ChangePasswordState> emit,
  ) async {
    if (event.newPassword != event.confirmPassword) {
      emit(
        state.copyWith(
          error: const ValidationException(
            fieldErrors: {},
            code: 'PASSWORD_MISMATCH',
          ),
          isSuccess: false,
        ),
      );
      return;
    }

    var policy = state.policy;
    if (policy == null) {
      emit(state.copyWith(isLoadingPolicy: true, clearError: true));
      try {
        policy = await _authApi.getPasswordPolicy();
        emit(
          state.copyWith(
            policy: policy,
            isLoadingPolicy: false,
            clearPolicyError: true,
          ),
        );
      } on AppException catch (error) {
        emit(state.copyWith(isLoadingPolicy: false, policyError: error));
        return;
      }
    }

    final evaluation = PasswordPolicyValidator.evaluate(
      event.newPassword,
      policy,
    );
    if (!evaluation.isValid) {
      emit(
        state.copyWith(
          error: const ValidationException(
            fieldErrors: {},
            code: 'PASSWORD_POLICY_NOT_MET',
          ),
          isSuccess: false,
        ),
      );
      return;
    }

    emit(state.copyWith(isSubmitting: true, clearError: true, isSuccess: false));
    try {
      final session = await _tokenVault.readSession();
      final trimmed2fa = event.twoFactorCode?.trim();
      final response = await _authApi.changePassword(
        currentPassword: event.currentPassword,
        newPassword: event.newPassword,
        twoFactorCode: trimmed2fa == null || trimmed2fa.isEmpty
            ? null
            : trimmed2fa,
        refreshToken: session?.refreshToken,
      );
      _onTokensRotated(response);
      emit(
        state.copyWith(isSubmitting: false, isSuccess: true, clearError: true),
      );
    } on AppException catch (error) {
      emit(
        state.copyWith(isSubmitting: false, error: error, isSuccess: false),
      );
    }
  }
}
