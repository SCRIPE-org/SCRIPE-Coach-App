import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/core/auth/auth_event.dart';
import 'package:scripe_coach/core/auth/auth_state.dart';
import 'package:scripe_coach/core/auth/safe_bloc.dart';
import 'package:scripe_coach/core/auth/token_vault.dart';
import 'package:scripe_coach/core/db/purge_service.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/features/auth/data/auth_api.dart';
import 'package:scripe_coach/features/auth/data/models/login_request.dart';
import 'package:scripe_coach/features/auth/data/models/login_response.dart';

/// The coach app's login/session state machine -- five backend-verified
/// states, corrected 2026-08-17 from an original 6-branch design that was
/// based on the Identity module's *admin* flow rather than the coach one
/// (see design spec §7.2, Task 13's finding). See `AuthState`'s doc
/// comments for what each state means and `AuthEvent`'s for each event.
///
/// ## Where the pending 2FA credentials live
///
/// [Requires2FA] carries the username/password that got the flow there,
/// rather than this bloc stashing them in a private field. That keeps every
/// transition a pure function of "current state + incoming event," which
/// is what makes `seed:`-based `bloc_test` cases possible for the 2FA
/// branches without first replaying a `LoginSubmitted`.
///
/// ## Why `LoginSubmitted` and `TwoFactorSubmitted` are both `droppable()`
///
/// The brief only requires it for `LoginSubmitted` (ordinary double-tap
/// protection). `TwoFactorSubmitted` gets the same transformer for a
/// sharper reason: a resent TOTP/backup code is not idempotent on this
/// backend -- `VerifyUser2FACommandHandler` rejects a replayed code with
/// `2FA_CODE_ALREADY_USED` (see `AuthApi.submit2fa`'s doc comment). Without
/// `droppable()`, a double-tap on the 2FA submit button would send the same
/// code twice concurrently and could turn a *correct* code into a
/// self-inflicted `2FA_CODE_ALREADY_USED` failure on the second flight.
class AuthBloc extends SafeBloc<AuthEvent, AuthState> {
  AuthBloc({
    required this._authApi,
    required this._tokenVault,
    required this._purgeService,
  }) : super(const AuthUnknown()) {
    on<AppStarted>(_onAppStarted);
    on<LoginSubmitted>(_onLoginSubmitted, transformer: droppable());
    on<TwoFactorSubmitted>(_onTwoFactorSubmitted, transformer: droppable());
    on<SessionExpired>(_onSessionExpired);
    on<SessionRevoked>(_onSessionRevoked);
    on<LogoutRequested>(_onLogoutRequested);
    on<AccountDeactivated>(_onAccountDeactivated);
  }

  final AuthApi _authApi;
  final TokenVault _tokenVault;
  final PurgeService _purgeService;

  Future<void> _onAppStarted(AppStarted event, Emitter<AuthState> emit) async {
    final session = await _tokenVault.readSession();
    emit(session != null ? const Authenticated() : const Unauthenticated());
  }

  Future<void> _onLoginSubmitted(
    LoginSubmitted event,
    Emitter<AuthState> emit,
  ) async {
    emit(const Authenticating());
    try {
      final response = await _authApi.login(
        LoginRequest(username: event.username, password: event.password),
      );
      if (response.requires2fa) {
        emit(Requires2FA(username: event.username, password: event.password));
        return;
      }
      await _saveSession(response);
      emit(const Authenticated());
    } on AppException catch (error) {
      // Covers every real login-time failure, including a 401
      // AUTH_ACCOUNT_DEACTIVATED -- that one is just a login-form error
      // here (no local session exists yet to purge). A *mid-session*
      // deactivation is a different signal entirely; see
      // [_onAccountDeactivated].
      emit(Unauthenticated(error: error));
    }
  }

  Future<void> _onTwoFactorSubmitted(
    TwoFactorSubmitted event,
    Emitter<AuthState> emit,
  ) async {
    final pending = state;
    if (pending is! Requires2FA) {
      // No credentials to verify the code against -- a stray or duplicate
      // event with nothing to attach it to. Nothing to do.
      return;
    }

    emit(const Authenticating());
    try {
      final response = await _authApi.submit2fa(
        identifier: pending.username,
        password: pending.password,
        code: event.code,
      );
      await _saveSession(response);
      emit(const Authenticated());
    } on AppException catch (error) {
      // Deliberate design choice (brief left this open): stay on
      // Requires2FA with the error attached rather than bouncing back to
      // Unauthenticated, so the user can retry the code without
      // re-entering their username and password.
      emit(
        Requires2FA(
          username: pending.username,
          password: pending.password,
          error: error,
        ),
      );
    }
  }

  Future<void> _onSessionExpired(
    SessionExpired event,
    Emitter<AuthState> emit,
  ) async {
    // Token clearing already happened upstream (RefreshInterceptor's hard
    // -logout path, design spec §7.1) before this event was raised -- this
    // handler is purely the UI-side reaction.
    emit(const Unauthenticated());
  }

  Future<void> _onSessionRevoked(
    SessionRevoked event,
    Emitter<AuthState> emit,
  ) async {
    // Same contract as SessionExpired -- see AuthEvent.SessionRevoked's
    // doc comment for why this is a separate event despite the identical
    // outcome here.
    emit(const Unauthenticated());
  }

  Future<void> _onLogoutRequested(
    LogoutRequested event,
    Emitter<AuthState> emit,
  ) async {
    final session = await _tokenVault.readSession();
    if (session != null) {
      try {
        await _authApi.logout(session.refreshToken);
      } on AppException {
        // Best-effort server-side revoke: a network blip must not trap
        // the user in an authenticated-looking state on their own device.
        // Local logout proceeds unconditionally below either way.
      }
    }
    // Deliberately TokenVault.clearSession(), not PurgeService.purge() --
    // a voluntary logout removes this device's session, it does not
    // crypto-shred the local database the way AccountDeactivated does.
    await _tokenVault.clearSession();
    emit(const Unauthenticated());
  }

  Future<void> _onAccountDeactivated(
    AccountDeactivated event,
    Emitter<AuthState> emit,
  ) async {
    await _purgeService.purge();
    emit(const Unauthenticated());
  }

  Future<void> _saveSession(LoginResponse response) => _tokenVault.saveSession(
    accessToken: response.accessToken,
    refreshToken: response.refreshToken,
    accessExpiresAt: response.accessExpiresAt,
  );
}
