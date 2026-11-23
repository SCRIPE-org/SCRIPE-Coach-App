import 'package:equatable/equatable.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';

/// The seven states `AuthBloc` can be in (unauthenticated, onboarding, and
/// authenticated session gates). Every branch here is backed by a real,
/// reachable coach-facing backend response; nothing here is speculative.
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
/// `requires2FA: true` and issued a single-use [twoFactorPendingToken] with
/// zero session tokens. Zero plaintext passwords or usernames are retained
/// in state: `VerifyUser2FACommandHandler` redeems [twoFactorPendingToken]
/// alongside the entered TOTP/backup code directly.
///
/// [error] carries a failed 2FA attempt's typed error (wrong code, already
/// -used code, 2FA no longer enabled) so the user can retry the code
/// without re-entering their credentials -- a 2FA failure stays on this
/// state rather than bouncing back to [Unauthenticated].
final class Requires2FA extends AuthState {
  const Requires2FA({
    required this.twoFactorPendingToken,
    this.error,
  });

  final String twoFactorPendingToken;
  final AppException? error;

  @override
  List<Object?> get props => [twoFactorPendingToken, error];
}

/// Account has an active forced password change requirement (`mcp=true` /
/// `mustChangePassword: true`) and must set a new password before accessing
/// protected coach routes.
final class MustChangePassword extends AuthState {
  const MustChangePassword({this.error});

  final AppException? error;

  @override
  List<Object?> get props => [error];
}

/// Account must complete mandatory 2FA enrollment (`mfa_enroll=true`) before
/// full access is granted.
///
/// [confirmationCompleted] becomes `true` once `POST /auth/user/2fa/confirm`
/// succeeds so a transient refresh failure only retries the token refresh
/// rather than re-confirming an already-enabled factor.
final class RequiresMfaEnrollment extends AuthState {
  const RequiresMfaEnrollment({
    this.confirmationCompleted = false,
    this.error,
  });

  final bool confirmationCompleted;
  final AppException? error;

  @override
  List<Object?> get props => [confirmationCompleted, error];
}

/// A valid session exists (either just established, or restored from
/// `TokenVault` at app start) and passed every onboarding gate. Session
/// details live in `TokenVault`, not duplicated onto this state.
final class Authenticated extends AuthState {
  const Authenticated();
}
