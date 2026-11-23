import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/core/auth/auth_event.dart';
import 'package:scripe_coach/core/auth/auth_state.dart';
import 'package:scripe_coach/core/auth/auth_token_refresher.dart';
import 'package:scripe_coach/core/auth/safe_bloc.dart';
import 'package:scripe_coach/core/auth/token_vault.dart';
import 'package:scripe_coach/core/db/purge_service.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/sync/offline_lease.dart';
import 'package:scripe_coach/core/sync/outbox_repository.dart';
import 'package:scripe_coach/features/auth/data/auth_api.dart';
import 'package:scripe_coach/features/auth/data/models/login_request.dart';
import 'package:scripe_coach/features/auth/data/models/login_response.dart';

/// The coach app's login/session state machine -- five backend-verified
/// states, corrected 2026-08-17 from an original 6-branch design that was
/// based on the Identity module's *admin* flow rather than the coach one
/// (see design spec §7.2, Task 13's finding). See `AuthState`'s doc
/// comments for what each state means and `AuthEvent`'s for each event.
///
/// ## Where the pending 2FA ticket lives
///
/// [Requires2FA] carries ONLY the single-use `twoFactorPendingToken`
/// returned by the primary login call -- zero plaintext passwords or
/// usernames are retained in BLoC state. That keeps every transition a pure
/// function of "current state + incoming event" without storing sensitive
/// credentials in memory.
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
///
/// ## Why `AppStarted` and `AccountDeactivated` are `droppable()` too
///
/// Both handlers can reach [PurgeService.purge] -- a destructive,
/// non-atomic sequence (destroy the DB key, close the handle, delete the
/// file and its `-wal`/`-shm` sidecars, delete the attachment cache). Two
/// of those overlapping is not something the operation is written to
/// survive, and both events genuinely arrive more than once:
///
///  - `AppStarted` is dispatched twice by design -- once by the composition
///    root during `bootstrap()`, once again from `SplashView.initState` --
///    and on an expired-lease cold start both would otherwise purge
///    concurrently.
///  - `AccountDeactivated` is raised by `RefreshInterceptor` per failing
///    request, so a burst of concurrent 401s from a switched-off account
///    produces a burst of identical events.
///
/// `droppable()` is the right transformer rather than `sequential()` in
/// both cases: the second event carries no new information, so running it
/// after the first is pure waste, not correctness.
class AuthBloc extends SafeBloc<AuthEvent, AuthState> {
  AuthBloc({
    required this._authApi,
    required this._tokenVault,
    required this._purgeService,
    required this._offlineLease,
    this._outboxRepository,
    this._ensureDatabaseOpen,
    this._onSessionRestored,
    this._tokenRefresher,
  }) : super(const AuthUnknown()) {
    on<AppStarted>(_onAppStarted, transformer: droppable());
    on<LoginSubmitted>(_onLoginSubmitted, transformer: droppable());
    on<TwoFactorSubmitted>(_onTwoFactorSubmitted, transformer: droppable());
    on<ForcePasswordChangeSubmitted>(
      _onForcePasswordChangeSubmitted,
      transformer: droppable(),
    );
    on<MfaEnrollmentConfirmed>(
      _onMfaEnrollmentConfirmed,
      transformer: droppable(),
    );
    on<SessionTokensRotated>(_onSessionTokensRotated);
    on<SessionExpired>(_onSessionExpired);
    on<SessionRevoked>(_onSessionRevoked);
    on<LogoutRequested>(_onLogoutRequested);
    on<AccountDeactivated>(_onAccountDeactivated, transformer: droppable());
  }

  final AuthApi _authApi;
  final TokenVault _tokenVault;
  final PurgeService _purgeService;
  final OfflineLease _offlineLease;
  final OutboxRepository? _outboxRepository;
  final Future<Object?> Function()? _ensureDatabaseOpen;
  final void Function()? _onSessionRestored;
  final AuthTokenRefresher? _tokenRefresher;

  /// Restores whatever session is already on disk -- and, **as part of the
  /// same handler, before ever emitting [Authenticated]**, checks whether
  /// the offline lease has expired (design spec §8/§9.4: "offline lease
  /// expires while offline -> reads refused, shred, re-bootstrap on
  /// reconnect").
  ///
  /// ## Why the lease check lives here and not in the splash screen
  ///
  /// An earlier version of this had `SplashView` perform the lease check
  /// itself, independently of this handler, after this handler had already
  /// emitted [Authenticated]. That created a real race: `bootstrap()`
  /// raises the *first* `AppStarted` before `runApp` is even called, giving
  /// this handler a substantial head start; the router's `authRedirect`
  /// (Task 19) evacuates `/splash` the *instant* `AuthState` resolves to
  /// [Authenticated] -- which it does correctly and immediately, that is
  /// its whole job. Given the head start, the router very likely unmounts
  /// `SplashView` before its independent, comparable-latency lease check
  /// finishes. A `PurgeService.purge()` call the screen fires is not itself
  /// racy (it doesn't need `mounted`), but the *correction* -- resettling
  /// `AuthState` back to [Unauthenticated] afterward -- was gated on
  /// `mounted` and got silently skipped once the widget was already gone.
  /// Net effect: local data genuinely crypto-shredded, but `AuthState`
  /// stuck on [Authenticated] with nothing to correct it -- the exact
  /// failure mode [OfflineLease]'s own doc comment calls the lease the
  /// "actual security boundary" against.
  ///
  /// Folding the check into this single async handler removes the race
  /// structurally rather than trying to win it: [Authenticated] is never
  /// emitted for a session whose lease has already expired, because the
  /// lease is checked (and, if needed, purged) *before* the only `emit`
  /// call that could produce [Authenticated] is reached. There is no
  /// widget-lifecycle dimension left to race against.
  Future<void> _onAppStarted(AppStarted event, Emitter<AuthState> emit) async {
    final session = await _tokenVault.readSession();
    if (session == null) {
      final outbox = _outboxRepository;
      final lastSubject = await _tokenVault.readLastSubject();
      if (outbox != null && lastSubject != null && lastSubject.isNotEmpty) {
        await _ensureDatabaseOpen?.call();
        final quarantined = await outbox.countQuarantined(
          ownerSubject: lastSubject,
        );
        emit(Unauthenticated(quarantinedCount: quarantined));
        return;
      }
      emit(const Unauthenticated());
      return;
    }

    final leaseStatus = await _offlineLease.check(DateTime.now());
    if (leaseStatus == LeaseStatus.expired) {
      final outbox = _outboxRepository;
      if (outbox != null) {
        await _ensureDatabaseOpen?.call();
        final unsyncedCount = await outbox.countUnsynced();
        if (unsyncedCount > 0) {
          final subject =
              TokenVault.extractSubjectFromJwt(session.accessToken) ??
              await _tokenVault.readLastSubject();
          final newlyQuarantined = await outbox.quarantinePending(
            ownerSubject: subject,
          );
          final totalQuarantined = newlyQuarantined > 0
              ? newlyQuarantined
              : await outbox.countQuarantined(ownerSubject: subject);
          await _tokenVault.clearSession();
          emit(
            Unauthenticated(
              error: const UnauthorizedException(code: 'OFFLINE_LEASE_EXPIRED'),
              quarantinedCount: totalQuarantined,
            ),
          );
          return;
        }
      }

      await _purgeService.purge();
      emit(const Unauthenticated());
      return;
    }

    final claims = TokenVault.decodeJwtClaims(session.accessToken);
    if (_claimIsTrue(claims, 'mcp')) {
      emit(const MustChangePassword());
      return;
    }
    if (_claimIsTrue(claims, 'mfa_enroll')) {
      emit(const RequiresMfaEnrollment());
      return;
    }

    await _ensureDatabaseOpen?.call();
    emit(const Authenticated());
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
        final pendingToken = response.twoFactorPendingToken;
        if (pendingToken == null || pendingToken.isEmpty) {
          emit(
            const Unauthenticated(
              error: ServerException(
                debugMessage:
                    '2FA challenge response missing twoFactorPendingToken',
              ),
            ),
          );
          return;
        }
        emit(Requires2FA(twoFactorPendingToken: pendingToken));
        return;
      }
      emit(await _resolveAndPersistAuthResponse(response));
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
        twoFactorPendingToken: pending.twoFactorPendingToken,
        code: event.code,
      );
      emit(await _resolveAndPersistAuthResponse(response));
    } on AppException catch (error) {
      // Stay on Requires2FA with the error attached rather than bouncing back
      // to Unauthenticated, so the user can retry the code against the same
      // pending 2FA challenge without re-entering credentials.
      emit(
        Requires2FA(
          twoFactorPendingToken: pending.twoFactorPendingToken,
          error: error,
        ),
      );
    }
  }

  Future<void> _onForcePasswordChangeSubmitted(
    ForcePasswordChangeSubmitted event,
    Emitter<AuthState> emit,
  ) async {
    if (state is! MustChangePassword) return;
    emit(const Authenticating());
    try {
      final session = await _tokenVault.readSession();
      final response = await _authApi.forceChangePassword(
        newPassword: event.newPassword,
        confirmPassword: event.confirmPassword,
        refreshToken: session?.refreshToken,
      );
      emit(await _resolveAndPersistAuthResponse(response));
    } on UnauthorizedException catch (error) {
      if (await _handleTerminalUnauthorized(error, emit)) return;
      emit(MustChangePassword(error: error));
    } on AppException catch (error) {
      emit(MustChangePassword(error: error));
    }
  }

  Future<void> _onMfaEnrollmentConfirmed(
    MfaEnrollmentConfirmed event,
    Emitter<AuthState> emit,
  ) async {
    final pending = state;
    if (pending is! RequiresMfaEnrollment) return;

    emit(const Authenticating());
    var confirmationCompleted = pending.confirmationCompleted;
    try {
      if (!confirmationCompleted) {
        final confirmation = await _authApi.confirm2fa(code: event.code);
        confirmationCompleted = true;
        if (!confirmation.refreshRequired) {
          final existing = await _tokenVault.readSession();
          if (existing != null) {
            emit(
              await _resolveAndPersistSessionTokens(
                accessToken: existing.accessToken,
                refreshToken: existing.refreshToken,
                accessExpiresAt: existing.accessExpiresAt,
              ),
            );
            return;
          }
        }
      }

      final refresher = _tokenRefresher;
      if (refresher == null) {
        throw const ServerException(
          debugMessage: 'Token refresher unavailable to finalize 2FA setup',
        );
      }
      final refreshed = await refresher.refresh();
      emit(
        await _resolveAndPersistSessionTokens(
          accessToken: refreshed.accessToken,
          refreshToken: refreshed.refreshToken,
          accessExpiresAt: refreshed.accessExpiresAt,
        ),
      );
    } on UnauthorizedException catch (error) {
      if (await _handleTerminalUnauthorized(error, emit)) return;
      emit(
        RequiresMfaEnrollment(
          confirmationCompleted: confirmationCompleted,
          error: error,
        ),
      );
    } on AppException catch (error) {
      emit(
        RequiresMfaEnrollment(
          confirmationCompleted: confirmationCompleted,
          error: error,
        ),
      );
    }
  }

  Future<void> _onSessionTokensRotated(
    SessionTokensRotated event,
    Emitter<AuthState> emit,
  ) async {
    emit(await _resolveAndPersistAuthResponse(event.response));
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
    final outbox = _outboxRepository;
    if (outbox != null) {
      final subject = await _tokenVault.readLastSubject();
      final quarantined = await outbox.quarantinePending(ownerSubject: subject);
      final totalQuarantined = quarantined > 0
          ? quarantined
          : await outbox.countQuarantined(ownerSubject: subject);
      if (totalQuarantined > 0) {
        emit(
          Unauthenticated(
            error: const UnauthorizedException(code: 'SESSION_REVOKED'),
            quarantinedCount: totalQuarantined,
          ),
        );
        return;
      }
    }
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
    await _offlineLease.clear();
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

  Future<AuthState> _resolveAndPersistAuthResponse(LoginResponse response) =>
      _resolveAndPersistSessionTokens(
        accessToken: response.accessToken,
        refreshToken: response.refreshToken,
        accessExpiresAt: response.accessExpiresAt,
        mustChangePasswordFlag: response.mustChangePassword,
        requireMfaEnrollmentFlag: response.requireMfaEnrollment,
      );

  Future<AuthState> _resolveAndPersistSessionTokens({
    required String accessToken,
    required String refreshToken,
    required DateTime accessExpiresAt,
    bool mustChangePasswordFlag = false,
    bool requireMfaEnrollmentFlag = false,
  }) async {
    // Isolate shared-device local storage BEFORE persisting a new account's
    // tokens or opening the database: if a prior coach left a preserved DB
    // behind (logout or quarantined mutations), a different (or unidentifiable)
    // incoming subject must crypto-shred the previous account's data first.
    final previousSubject = await _tokenVault.readLastSubject();
    final incomingSubject = TokenVault.extractSubjectFromJwt(accessToken);
    if (previousSubject != null &&
        previousSubject.isNotEmpty &&
        incomingSubject != previousSubject) {
      await _purgeService.purge();
    }

    final claims = TokenVault.decodeJwtClaims(accessToken);
    final mustChangePassword =
        mustChangePasswordFlag || _claimIsTrue(claims, 'mcp');
    final requireMfaEnrollment =
        requireMfaEnrollmentFlag || _claimIsTrue(claims, 'mfa_enroll');

    if (mustChangePassword) {
      // Restricted onboarding sessions may persist tokens only to authenticate
      // force-change-password and logout calls -- never renew offline access or
      // unlock protected sync until all onboarding gates clear.
      await _offlineLease.clear();
      await _tokenVault.saveSession(
        accessToken: accessToken,
        refreshToken: refreshToken,
        accessExpiresAt: accessExpiresAt,
      );
      return const MustChangePassword();
    }

    if (requireMfaEnrollment) {
      await _offlineLease.clear();
      await _tokenVault.saveSession(
        accessToken: accessToken,
        refreshToken: refreshToken,
        accessExpiresAt: accessExpiresAt,
      );
      return const RequiresMfaEnrollment();
    }

    // Full session granted: establish the bounded offline boundary before
    // persisting credentials or exposing an authenticated state.
    await _offlineLease.renewWithDefaultHorizon(DateTime.now());
    await _ensureDatabaseOpen?.call();
    await _tokenVault.saveSession(
      accessToken: accessToken,
      refreshToken: refreshToken,
      accessExpiresAt: accessExpiresAt,
    );
    final outbox = _outboxRepository;
    if (outbox != null) {
      final subject =
          TokenVault.extractSubjectFromJwt(accessToken) ??
          await _tokenVault.readLastSubject();
      final restored = await outbox.restoreQuarantined(ownerSubject: subject);
      if (restored > 0) {
        _onSessionRestored?.call();
      }
    }
    return const Authenticated();
  }

  Future<bool> _handleTerminalUnauthorized(
    UnauthorizedException error,
    Emitter<AuthState> emit,
  ) async {
    if (error.code == 'AUTH_ACCOUNT_DEACTIVATED') {
      await _purgeService.purge();
      emit(Unauthenticated(error: error));
      return true;
    }
    if (error.code == 'SESSION_REVOKED' ||
        error.code == 'SESSION_EXPIRED' ||
        error.code == 'SESSION_INVALID_TOKEN') {
      await _tokenVault.clearSession();
      emit(Unauthenticated(error: error));
      return true;
    }
    return false;
  }

  static bool _claimIsTrue(Map<String, dynamic>? claims, String key) {
    final value = claims?[key];
    return value == true || (value is String && value.toLowerCase() == 'true');
  }
}
