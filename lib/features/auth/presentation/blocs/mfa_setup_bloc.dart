import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/core/auth/safe_bloc.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/features/auth/data/auth_api.dart';
import 'package:scripe_coach/features/auth/data/models/enable_two_factor_result.dart';

/// Events handled by [MfaSetupBloc].
sealed class MfaSetupEvent extends Equatable {
  const MfaSetupEvent();

  @override
  List<Object?> get props => const [];
}

/// Initializes or retries 2FA secret/QR/backup-code provisioning.
final class MfaSetupRequested extends MfaSetupEvent {
  const MfaSetupRequested();
}

/// States emitted by [MfaSetupBloc].
sealed class MfaSetupState extends Equatable {
  const MfaSetupState();

  @override
  List<Object?> get props => const [];
}

final class MfaSetupInitial extends MfaSetupState {
  const MfaSetupInitial();
}

final class MfaSetupLoading extends MfaSetupState {
  const MfaSetupLoading();
}

final class MfaSetupLoaded extends MfaSetupState {
  const MfaSetupLoaded(this.result);

  final EnableTwoFactorResult result;

  @override
  List<Object?> get props => [result];
}

final class MfaSetupFailure extends MfaSetupState {
  const MfaSetupFailure(this.error);

  final AppException error;

  @override
  List<Object?> get props => [error];
}

/// Provisions the coach's authenticator secret and backup codes during mandatory
/// 2FA enrollment (`POST /auth/user/2fa/enable`).
class MfaSetupBloc extends SafeBloc<MfaSetupEvent, MfaSetupState> {
  MfaSetupBloc({required this._authApi}) : super(const MfaSetupInitial()) {
    on<MfaSetupRequested>(_onRequested, transformer: droppable());
  }

  final AuthApi _authApi;

  Future<void> _onRequested(
    MfaSetupRequested event,
    Emitter<MfaSetupState> emit,
  ) async {
    if (state is MfaSetupLoaded) return;
    emit(const MfaSetupLoading());
    try {
      final result = await _authApi.enable2fa();
      emit(MfaSetupLoaded(result));
    } on AppException catch (error) {
      emit(MfaSetupFailure(error));
    }
  }
}
