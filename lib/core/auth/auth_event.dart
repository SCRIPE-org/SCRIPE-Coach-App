import 'package:equatable/equatable.dart';
import 'package:scripe_coach/features/auth/data/models/login_response.dart';

/// Every intent [AuthBloc] reacts to. Past-tense names per this app's Bloc
/// convention (design spec §11) -- an event is something that already
/// happened (the user submitted the form), not a command name.
///
/// Sealed so every `on<...>` registration in `AuthBloc` and every switch
/// over an [AuthEvent] is exhaustiveness-checked by the compiler.
sealed class AuthEvent extends Equatable {
  const AuthEvent();

  @override
  List<Object?> get props => const [];
}

/// Raised once at app launch (splash screen) to resolve whatever session
/// state is already on disk, before any user interaction.
final class AppStarted extends AuthEvent {
  const AppStarted();
}

/// The login form was submitted. [username] matches `AuthApi.login`'s
/// `LoginRequest.username` field name exactly -- it accepts a username or
/// an email value server-side, but the wire field (and this event's field)
/// is always `username`.
final class LoginSubmitted extends AuthEvent {
  const LoginSubmitted({required this.username, required this.password});

  final String username;
  final String password;

  @override
  List<Object?> get props => [username, password];
}

/// The 2FA form was submitted with [code]. `AuthBloc` pairs [code] with the
/// single-use `twoFactorPendingToken` held on `Requires2FA` (zero plaintext
/// credentials retained in state).
final class TwoFactorSubmitted extends AuthEvent {
  const TwoFactorSubmitted({required this.code});

  final String code;

  @override
  List<Object?> get props => [code];
}

/// The session is no longer valid and local tokens have already been
/// cleared by the caller (`RefreshInterceptor`'s hard-logout path, per
/// design spec §7.1) -- this event is purely the UI-side reaction, driving
/// `AuthBloc` back to `Unauthenticated` so the router can redirect to the
/// login screen.
final class SessionExpired extends AuthEvent {
  const SessionExpired();
}

/// A device-level session revocation was detected (e.g. this device's
/// refresh token was invalidated from elsewhere). Same contract and same
/// `AuthBloc` outcome as [SessionExpired] -- modeled as a distinct event
/// only so the raising side (and the audit trail `AppBlocObserver` reads
/// off the event stream, per design spec §11) can record *why* the session
/// ended, without `AuthBloc`'s own transition logic needing to care about
/// the distinction.
final class SessionRevoked extends AuthEvent {
  const SessionRevoked();
}

/// The user explicitly asked to log out.
final class LogoutRequested extends AuthEvent {
  const LogoutRequested();
}

/// The backend reported (mid-session) that this account has been
/// deactivated -- distinct from a login-time `AUTH_ACCOUNT_DEACTIVATED`
/// failure (which never reaches this event; it surfaces as a typed error on
/// `Unauthenticated` from the login form, since no local session exists yet
/// to purge). This event fires only when a *session that already existed on
/// this device* turns out to belong to a deactivated account, which is what
/// makes a full local purge the correct response.
final class AccountDeactivated extends AuthEvent {
  const AccountDeactivated();
}

/// The forced-password-change form was submitted (`MustChangePassword`).
final class ForcePasswordChangeSubmitted extends AuthEvent {
  const ForcePasswordChangeSubmitted({
    required this.newPassword,
    required this.confirmPassword,
  });

  final String newPassword;
  final String confirmPassword;

  @override
  List<Object?> get props => [newPassword, confirmPassword];
}

/// The user submitted an authenticator verification [code] to complete
/// mandatory 2FA enrollment (`RequiresMfaEnrollment`).
final class MfaEnrollmentConfirmed extends AuthEvent {
  const MfaEnrollmentConfirmed({required this.code});

  final String code;

  @override
  List<Object?> get props => [code];
}

/// Session tokens were rotated in-place by an authenticated operation such as
/// `POST /auth/user/change-password`.
final class SessionTokensRotated extends AuthEvent {
  const SessionTokensRotated(this.response);

  final LoginResponse response;

  @override
  List<Object?> get props => [response];
}
