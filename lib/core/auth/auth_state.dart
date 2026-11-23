import 'package:equatable/equatable.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';

/// The five states `AuthBloc` can be in -- corrected 2026-08-17 from an
/// original 6-branch design that was based on the Identity module's
/// *admin* login flow (see design spec §7.2 and Task 13's finding). Every
/// branch here is backed by a real, reachable coach-facing backend
/// response; nothing here is speculative.
///
/// Sealed so the router's redirect authority (Task 19) and every screen
/// that switches on auth state get exhaustiveness checking from the
/// compiler.
sealed class AuthState extends Equatable {
  const AuthState();

  @override
  List<Object?> get props => const [];
}

/// Initial state, before `AppStarted` has been handled. Distinct from
/// [Unauthenticated] so the splash screen can tell "haven't checked yet"
/// apart from "checked, and there is no session" -- the former should show
/// a loading indicator, the latter should navigate to the login screen.
final class AuthUnknown extends AuthState {
  const AuthUnknown();
}

/// No valid session. [error] carries the typed failure from the most
/// recent login attempt (invalid credentials, locked account, deactivated
/// account, or a network/server failure) for inline display on the login
/// form -- `null` for a plain "never logged in" / logged-out state.
///
/// [quarantinedCount] is non-zero when local unsynchronized coach mutations
/// were safely quarantined (e.g. on `SESSION_REVOKED` or bounded offline-lease
/// expiry) so the login form can reassure the coach that their offline work
/// is preserved and will resume syncing after re-authentication.
final class Unauthenticated extends AuthState {
  const Unauthenticated({this.error, this.quarantinedCount = 0});

  final AppException? error;
  final int quarantinedCount;

  @override
  List<Object?> get props => [error, quarantinedCount];
}

/// A login or 2FA-verify call is in flight. Reused for both call sites
/// (rather than adding a sixth state) -- both are "a credential-verifying
/// backend call the user must not be able to double-submit while it's
/// running," and `droppable()` already prevents that regardless of which
/// screen raised it.
final class Authenticating extends AuthState {
  const Authenticating();
}

/// The account has 2FA enabled; the login call succeeded with
/// `requires2FA: true` and issued no tokens. [username] and [password] are
/// the credentials that got here -- carried on the *state*, not stashed in
/// a private field on `AuthBloc`, so that verifying the second factor
/// (`VerifyUser2FACommandHandler` re-validates the password alongside the
/// code -- see `AuthApi.submit2fa`'s doc comment) never depends on mutable
/// bloc-instance state a test can't see or seed directly.
///
/// [error] carries a failed 2FA attempt's typed error (wrong code, already
/// -used code, 2FA no longer enabled) so the user can retry the code
/// without re-entering their username and password -- a 2FA failure stays
/// on this state rather than bouncing back to [Unauthenticated].
final class Requires2FA extends AuthState {
  const Requires2FA({
    required this.username,
    required this.password,
    this.error,
  });

  final String username;
  final String password;
  final AppException? error;

  @override
  List<Object?> get props => [username, password, error];
}

/// A valid session exists (either just established, or restored from
/// `TokenVault` at app start). Session details live in `TokenVault`, not
/// duplicated onto this state.
final class Authenticated extends AuthState {
  const Authenticated();
}
