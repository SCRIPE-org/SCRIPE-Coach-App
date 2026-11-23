import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/core/auth/safe_bloc.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/features/auth/data/auth_api.dart';
import 'package:scripe_coach/features/auth/data/models/password_policy.dart';

/// Events handled by [PasswordPolicyBloc].
sealed class PasswordPolicyEvent extends Equatable {
  const PasswordPolicyEvent();

  @override
  List<Object?> get props => const [];
}

/// Requests fetching the effective [PasswordPolicy].
final class PasswordPolicyLoadRequested extends PasswordPolicyEvent {
  const PasswordPolicyLoadRequested({this.tenantCode});

  final String? tenantCode;

  @override
  List<Object?> get props => [tenantCode];
}

/// States emitted by [PasswordPolicyBloc].
sealed class PasswordPolicyState extends Equatable {
  const PasswordPolicyState();

  @override
  List<Object?> get props => const [];
}

final class PasswordPolicyInitial extends PasswordPolicyState {
  const PasswordPolicyInitial();
}

final class PasswordPolicyLoading extends PasswordPolicyState {
  const PasswordPolicyLoading();
}

final class PasswordPolicyLoaded extends PasswordPolicyState {
  const PasswordPolicyLoaded(this.policy);

  final PasswordPolicy policy;

  @override
  List<Object?> get props => [policy];
}

final class PasswordPolicyLoadFailure extends PasswordPolicyState {
  const PasswordPolicyLoadFailure(this.error);

  final AppException error;

  @override
  List<Object?> get props => [error];
}

/// Fetches and caches the tenant's dynamic [PasswordPolicy] for onboarding views.
class PasswordPolicyBloc
    extends SafeBloc<PasswordPolicyEvent, PasswordPolicyState> {
  PasswordPolicyBloc({required this._authApi})
    : super(const PasswordPolicyInitial()) {
    on<PasswordPolicyLoadRequested>(_onRequested, transformer: restartable());
  }

  final AuthApi _authApi;

  Future<void> _onRequested(
    PasswordPolicyLoadRequested event,
    Emitter<PasswordPolicyState> emit,
  ) async {
    emit(const PasswordPolicyLoading());
    try {
      final policy = await _authApi.getPasswordPolicy(
        tenantCode: event.tenantCode,
      );
      emit(PasswordPolicyLoaded(policy));
    } on AppException catch (error) {
      emit(PasswordPolicyLoadFailure(error));
    }
  }
}
