import 'package:scripe_coach/core/auth/token_vault.dart';

/// Exchanges the stored refresh token for a fresh session against the
/// backend's refresh endpoint.
///
/// Deliberately tiny: `RefreshInterceptor` owns *when* a refresh may happen
/// (single-flight + staleness guards) and owns persisting the result, so all
/// this contract has to describe is the one network call. The real HTTP
/// implementation lands in Task 13; the interceptor only ever sees this
/// interface, which is what keeps its concurrency behavior testable without
/// a server.
///
/// ## Implementation requirements (not optional)
///
/// - **Use a separate, bare `Dio` instance** -- no `AuthInterceptor`, no
///   `RefreshInterceptor`, no retry. Two independent reasons:
///   1. *Recursion*: a refresh call that 401s and is itself routed through
///      `RefreshInterceptor` would try to refresh in order to refresh.
///   2. *Deadlock*: `RefreshInterceptor` is a `QueuedInterceptor`, and its
///      error queue only advances when the active handler completes. The
///      active handler is the one awaiting this call, so an error dispatched
///      into that same queue would wait forever behind the request waiting
///      for it.
/// - **Do not persist the result.** Returning it lets the interceptor make
///   refresh-then-save a single critical section, which is what stops a
///   concurrent 401 from reading a not-yet-updated vault and refreshing a
///   second time.
/// - **Throw `UnauthorizedException` carrying the backend `code`** (e.g.
///   `SESSION_REVOKED`, `SESSION_INVALID_TOKEN`, `SESSION_EXPIRED`,
///   `AUTH_ACCOUNT_DEACTIVATED`) when the server rejects the refresh token.
///   That -- and only that -- is what the interceptor treats as a hard
///   logout. Transport failures must surface as their own exception type
///   (`NetworkException`, `TimeoutException`, `ServerException`, ...) so a
///   connectivity blip never destroys a working session on this
///   offline-first app.
///
/// This app's backend rotates and revokes refresh tokens **immediately, with
/// zero grace period**, so a second concurrent call to this method with the
/// same refresh token is guaranteed to fail with `SESSION_REVOKED` and log a
/// working coach out mid-session. Every guard in `RefreshInterceptor` exists
/// to make sure that second call never happens.
abstract class AuthTokenRefresher {
  /// Performs one refresh round trip and returns the new [SessionTokens].
  Future<SessionTokens> refresh();
}
