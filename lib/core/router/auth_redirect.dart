import 'package:scripe_coach/core/auth/auth_state.dart';

/// The app's route paths -- single source of truth, shared between this
/// file's redirect targets and `app_router.dart`'s route declarations, so
/// the two can never drift apart into two different strings for "the login
/// screen."
///
/// `/locked` is deliberately **not** a target of [authRedirect]: it is
/// Task 17's local, on-device inactivity lock (`InactivityService`),
/// layered on top of an already-`Authenticated` session, not a distinct
/// `AuthState` branch. See [authRedirect]'s doc comment.
const splashPath = '/splash';
const loginPath = '/login';
const login2faPath = '/login/2fa';
const forgotPasswordPath = '/login/forgot-password';
const forceChangePasswordPath = '/login/force-change-password';
const mfaEnrollPath = '/login/mfa-enroll';
const lockedPath = '/locked';
const homePath = '/home';
const settingsPath = '/settings';
const changePasswordPath = '/settings/change-password';

/// The single source of redirect authority for the app's router (used as
/// `GoRouter`'s one top-level `redirect`, see `app_router.dart`). A pure
/// function of "what auth state are we in" and "where are we trying to
/// go" -- no `BuildContext`, no side effects, trivially table-testable.
///
/// Mapping (exhaustive over all 7 [AuthState] branches -- the switch below
/// has no `default`/wildcard arm on purpose, so adding an 8th branch to the
/// sealed [AuthState] is a compile error here until this table is updated
/// too):
///
/// - [AuthUnknown] -- app hasn't checked for a session yet -- always
///   [splashPath], except when already there (returning `null` when the
///   target already matches [location] is what stops `GoRouter` from
///   looping a redirect back into itself).
/// - [Unauthenticated] -- no valid session -- always [loginPath], except
///   when already there. [Unauthenticated.error] carries a login-form
///   error message; it does not change *where* the user is routed.
/// - [Authenticating] -- a login or 2FA-verify call is in flight. This is
///   a transient overlay on whichever of [loginPath]/[login2faPath] the
///   user was already on when they submitted -- it never forces a
///   redirect of its own (`null` unconditionally). There is no dedicated
///   "authenticating" screen/route to send anyone to.
/// - [Requires2FA] -- login succeeded but a second factor is pending --
///   always [login2faPath], except when already there.
/// - [Authenticated] -- a valid session exists. Bounced off any
///   `/login`-prefixed location (covers both [loginPath] and
///   [login2faPath]) and off [splashPath] to [homePath]; left alone (`null`)
///   everywhere else, including [lockedPath] and [settingsPath] and
///   [homePath] itself -- deliberately, since [lockedPath]'s own guard
///   (Task 17's `InactivityService`, layered on top of an authenticated
///   session) is a separate, narrower redirect concern this function does
///   not own. Keeping the two apart is the point: this function only ever
///   answers "does the *auth* state allow being here," never "has this
///   authenticated session gone idle."
String? authRedirect({required AuthState state, required String location}) {
  return switch (state) {
    AuthUnknown() => location == splashPath ? null : splashPath,
    Unauthenticated() =>
      (location == loginPath || location == forgotPasswordPath)
          ? null
          : loginPath,
    Authenticating() => null,
    Requires2FA() => location == login2faPath ? null : login2faPath,
    MustChangePassword() =>
      location == forceChangePasswordPath ? null : forceChangePasswordPath,
    RequiresMfaEnrollment() => location == mfaEnrollPath ? null : mfaEnrollPath,
    Authenticated() =>
      location.startsWith(loginPath) || location == splashPath
          ? homePath
          : null,
  };
}
