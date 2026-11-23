import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/core/auth/safe_bloc.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/features/auth/data/auth_api.dart';
import 'package:scripe_coach/features/auth/data/models/password_policy.dart';
import 'package:scripe_coach/features/auth/domain/password_policy_validator.dart';

/// Past-tense events driving [PasswordRecoveryBloc].
sealed class PasswordRecoveryEvent extends Equatable {
  const PasswordRecoveryEvent();

  @override
  List<Object?> get props => const [];
}

/// Requested or retried loading the active password policy during recovery.
final class PasswordRecoveryPolicyRequested extends PasswordRecoveryEvent {
  const PasswordRecoveryPolicyRequested({this.tenantCode});

  final String? tenantCode;

  @override
  List<Object?> get props => [tenantCode];
}

/// Submitted an email address to receive a password-reset OTP.
final class PasswordResetOtpRequested extends PasswordRecoveryEvent {
  const PasswordResetOtpRequested({required this.email, this.tenantCode});

  final String email;
  final String? tenantCode;

  @override
  List<Object?> get props => [email, tenantCode];
}

/// Submitted the OTP code and new password on step 2 of password recovery.
final class PasswordResetSubmitted extends PasswordRecoveryEvent {
  const PasswordResetSubmitted({
    required this.email,
    required this.code,
    required this.newPassword,
    required this.confirmPassword,
  });

  final String email;
  final String code;
  final String newPassword;
  final String confirmPassword;

  @override
  List<Object?> get props => [email, code, newPassword, confirmPassword];
}

/// Returned to the initial email-entry step.
final class PasswordRecoveryRestarted extends PasswordRecoveryEvent {
  const PasswordRecoveryRestarted();
}

/// States emitted by [PasswordRecoveryBloc].
sealed class PasswordRecoveryState extends Equatable {
  const PasswordRecoveryState();

  @override
  List<Object?> get props => const [];
}

/// Step 1: enter email to request an OTP.
final class PasswordRecoveryEmailStep extends PasswordRecoveryState {
  const PasswordRecoveryEmailStep({this.isSubmitting = false, this.error});

  final bool isSubmitting;
  final AppException? error;

  @override
  List<Object?> get props => [isSubmitting, error];
}

/// Step 2: enter OTP code and a new password validated against [policy].
final class PasswordRecoveryOtpStep extends PasswordRecoveryState {
  const PasswordRecoveryOtpStep({
    required this.email,
    this.tenantCode,
    this.policy,
    this.isLoadingPolicy = false,
    this.policyError,
    this.isSubmitting = false,
    this.error,
  });

  final String email;
  final String? tenantCode;
  final PasswordPolicy? policy;
  final bool isLoadingPolicy;
  final AppException? policyError;
  final bool isSubmitting;
  final AppException? error;

  PasswordRecoveryOtpStep copyWith({
    String? email,
    String? tenantCode,
    PasswordPolicy? policy,
    bool clearPolicy = false,
    bool? isLoadingPolicy,
    AppException? policyError,
    bool clearPolicyError = false,
    bool? isSubmitting,
    AppException? error,
    bool clearError = false,
  }) {
    return PasswordRecoveryOtpStep(
      email: email ?? this.email,
      tenantCode: tenantCode ?? this.tenantCode,
      policy: clearPolicy ? null : (policy ?? this.policy),
      isLoadingPolicy: isLoadingPolicy ?? this.isLoadingPolicy,
      policyError: clearPolicyError ? null : (policyError ?? this.policyError),
      isSubmitting: isSubmitting ?? this.isSubmitting,
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  List<Object?> get props => [
    email,
    tenantCode,
    policy,
    isLoadingPolicy,
    policyError,
    isSubmitting,
    error,
  ];
}

/// Final step: password reset succeeded; prompt coach to sign in with the new
/// password.
final class PasswordRecoverySuccess extends PasswordRecoveryState {
  const PasswordRecoverySuccess({required this.email});

  final String email;

  @override
  List<Object?> get props => [email];
}

/// Coordinates coach forgot-password OTP request, dynamic [PasswordPolicy]
/// retrieval, client-side policy pre-validation (preventing premature OTP
/// attempts on invalid passwords), and OTP reset submission.
class PasswordRecoveryBloc
    extends SafeBloc<PasswordRecoveryEvent, PasswordRecoveryState> {
  PasswordRecoveryBloc({required this._authApi})
    : super(const PasswordRecoveryEmailStep()) {
    on<PasswordResetOtpRequested>(_onOtpRequested, transformer: droppable());
    on<PasswordRecoveryPolicyRequested>(
      _onPolicyRequested,
      transformer: restartable(),
    );
    on<PasswordResetSubmitted>(_onResetSubmitted, transformer: droppable());
    on<PasswordRecoveryRestarted>(_onRestarted);
  }

  final AuthApi _authApi;

  Future<void> _onOtpRequested(
    PasswordResetOtpRequested event,
    Emitter<PasswordRecoveryState> emit,
  ) async {
    final trimmedEmail = event.email.trim();
    emit(const PasswordRecoveryEmailStep(isSubmitting: true));
    try {
      await _authApi.requestPasswordReset(email: trimmedEmail);
    } on AppException catch (error) {
      emit(PasswordRecoveryEmailStep(isSubmitting: false, error: error));
      return;
    }

    final otpStep = PasswordRecoveryOtpStep(
      email: trimmedEmail,
      tenantCode: event.tenantCode,
      isLoadingPolicy: true,
    );
    emit(otpStep);
    await _loadPolicyIntoStep(otpStep, emit);
  }

  Future<void> _onPolicyRequested(
    PasswordRecoveryPolicyRequested event,
    Emitter<PasswordRecoveryState> emit,
  ) async {
    final current = state;
    if (current is! PasswordRecoveryOtpStep) return;
    final loadingStep = current.copyWith(
      tenantCode: event.tenantCode ?? current.tenantCode,
      isLoadingPolicy: true,
      clearPolicyError: true,
    );
    emit(loadingStep);
    await _loadPolicyIntoStep(loadingStep, emit);
  }

  Future<void> _loadPolicyIntoStep(
    PasswordRecoveryOtpStep step,
    Emitter<PasswordRecoveryState> emit,
  ) async {
    try {
      final policy = await _authApi.getPasswordPolicy(
        tenantCode: step.tenantCode,
      );
      final latest = state;
      if (latest is PasswordRecoveryOtpStep) {
        emit(
          latest.copyWith(
            policy: policy,
            isLoadingPolicy: false,
            clearPolicyError: true,
          ),
        );
      }
    } on AppException catch (error) {
      final latest = state;
      if (latest is PasswordRecoveryOtpStep) {
        emit(latest.copyWith(isLoadingPolicy: false, policyError: error));
      }
    }
  }

  Future<void> _onResetSubmitted(
    PasswordResetSubmitted event,
    Emitter<PasswordRecoveryState> emit,
  ) async {
    final current = state;
    if (current is! PasswordRecoveryOtpStep) return;

    if (event.newPassword != event.confirmPassword) {
      emit(
        current.copyWith(
          error: const ValidationException(
            fieldErrors: {},
            code: 'PASSWORD_MISMATCH',
          ),
        ),
      );
      return;
    }

    var activePolicy = current.policy;
    if (activePolicy == null) {
      final loading = current.copyWith(
        isLoadingPolicy: true,
        clearPolicyError: true,
        clearError: true,
      );
      emit(loading);
      try {
        activePolicy = await _authApi.getPasswordPolicy(
          tenantCode: current.tenantCode,
        );
        emit(loading.copyWith(policy: activePolicy, isLoadingPolicy: false));
      } on AppException catch (error) {
        emit(loading.copyWith(isLoadingPolicy: false, policyError: error));
        return;
      }
    }

    final evaluation = PasswordPolicyValidator.evaluate(
      event.newPassword,
      activePolicy,
    );
    if (!evaluation.isValid) {
      emit(
        current.copyWith(
          policy: activePolicy,
          isLoadingPolicy: false,
          error: const ValidationException(
            fieldErrors: {},
            code: 'PASSWORD_POLICY_NOT_MET',
          ),
        ),
      );
      return;
    }

    final submitting = current.copyWith(
      policy: activePolicy,
      isLoadingPolicy: false,
      isSubmitting: true,
      clearError: true,
    );
    emit(submitting);

    try {
      await _authApi.resetPassword(
        email: current.email,
        code: event.code.trim(),
        newPassword: event.newPassword,
      );
      emit(PasswordRecoverySuccess(email: current.email));
    } on AppException catch (error) {
      // Preserve email, loaded policy, and OTP step on failure so 422
      // password or OTP errors never force the coach to restart from step 1.
      emit(submitting.copyWith(isSubmitting: false, error: error));
    }
  }

  void _onRestarted(
    PasswordRecoveryRestarted event,
    Emitter<PasswordRecoveryState> emit,
  ) {
    emit(const PasswordRecoveryEmailStep());
  }
}
