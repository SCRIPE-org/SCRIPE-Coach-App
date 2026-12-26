import 'dart:async';

import 'package:dio/dio.dart';
import 'package:scripe_coach/core/auth/auth_token_refresher.dart';
import 'package:scripe_coach/core/auth/token_vault.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/network/auth_interceptor.dart';
import 'package:scripe_coach/core/network/error_mapper.dart';

/// Turns a 401 into a transparent token refresh + request replay, without
/// ever issuing two refresh calls for the same rotation.
///
/// ## Why this is the most concurrency-sensitive class in the app
///
/// This backend rotates refresh tokens and revokes the old one
/// **immediately, with zero grace period** (`RevokedReason = "Replaced by
/// new token"`). A second refresh call carrying the token the first one just
/// replaced does not merely fail -- it comes back `SESSION_REVOKED`, which
/// is indistinguishable from a real revocation and hard-logs a working coach
/// out mid-session. Any burst of parallel requests (a sync flush, a screen
/// loading four widgets at once) can produce N simultaneous 401s the moment
/// the access token expires, so "N 401s must produce exactly one refresh" is
/// a correctness requirement, not an optimization.
///
/// [QueuedInterceptor] alone does **not** deliver that. Its own docs are
/// explicit that `onRequest`, `onResponse` and `onError` are three separate
/// queues running in parallel; it serializes error handling against other
/// error handling, and nothing else. Leaning on that as if it were a mutex
/// would be a bug, so two independent guards do the real work:
///
/// 1. **Staleness guard.** The token a request was actually sent with is
///    stamped on it by [AuthInterceptor] under [authAccessTokenExtraKey].
///    On a 401, if that stamp no longer matches the vault's current access
///    token, some other request already refreshed after this one went out --
///    so this 401 is stale news. Replay with the current token; do not
///    refresh.
/// 2. **Single-flight.** When a refresh genuinely is needed, the future for
///    it is stored in [_inFlight] **before any `await`**, so a concurrent
///    caller can only ever find it already there and await the same result.
///    The classic broken shape -- checking the field, awaiting, and only
///    then assigning -- leaves exactly the window this class exists to
///    close.
///
/// The shared future spans refresh **and** persistence (see [_runFlight]):
/// it is cleared only once the new token is in the vault, so a late-arriving
/// 401 either joins the flight or reads a vault that already holds the new
/// token. Clearing it between the network call and the write would reopen
/// the race on the staleness guard's read. A failed flight likewise owns the
/// hard logout it implies, so the session is cleared and exactly one of
/// `onSessionExpired` / `onAccountDeactivated` raised once, however many
/// 401s were waiting on it.
///
/// ## Wiring requirements
///
/// - [replayClient] and the [AuthTokenRefresher]'s own client must be
///   **separate `Dio` instances that do not contain this interceptor**.
///   Routing either through the main client re-enters this class's error
///   queue -- which is still occupied by the very handler awaiting the call
///   -- and deadlocks the request permanently (the queue only advances when
///   the active handler completes). Using a bare client also removes any
///   possibility of a refresh/replay loop: a replay that 401s again simply
///   surfaces as an error instead of triggering another refresh.
/// - Install this **after** [AuthInterceptor], which is what stamps the
///   token the staleness guard compares against.
class RefreshInterceptor extends QueuedInterceptor {
  RefreshInterceptor({
    required this._vault,
    required this._refresher,
    required this._replayClient,
    required this._onSessionExpired,
    required this._onAccountDeactivated,
  });

  /// Backend code (`ErrorCodes.AccountDeactivated`) for a customer account or tenant
  /// that has been switched off. It arrives as a 401, and no token swap can
  /// fix it, so it is a terminal branch: the error surfaces typed **and**
  /// [_onAccountDeactivated] is raised so `AuthBloc` runs the full local
  /// purge (design spec §7.1 / §9.4, edge case §20.7).
  static const String accountDeactivatedCode = 'AUTH_ACCOUNT_DEACTIVATED';

  final TokenVault _vault;
  final AuthTokenRefresher _refresher;
  final Dio _replayClient;

  /// Fired once per hard logout, never once per queued request.
  final void Function() _onSessionExpired;

  /// Fired when the backend reports this account is deactivated -- the
  /// crypto-shred signal, not the ordinary-logout one.
  ///
  /// ## Why this is a second callback rather than a flag on the first
  ///
  /// `AUTH_ACCOUNT_DEACTIVATED` and an expired/revoked session are two
  /// different local outcomes, not two labels for the same one:
  /// `SessionExpired` drives an ordinary logout (tokens gone, local
  /// database kept), while a deactivated account has to reach
  /// `PurgeService.purge()` -- destroy the DB key, close and delete the
  /// database, verify the reopen fails. Raising the generic signal for both
  /// would race a plain logout against the purge and could leave youth
  /// -sports data on a deactivated account's device, which is exactly what
  /// §9.4 exists to prevent. Raising *neither* -- what this class did
  /// before, on the theory that the typed error alone would drive the purge
  /// -- left nothing in `lib/` dispatching `AccountDeactivated` at all, so
  /// the purge branch was reachable only from tests.
  ///
  /// Fired from **both** places the code can arrive, because both are real:
  ///
  ///  - the original request's own 401 (the common path -- an access token
  ///    that is still within its lifetime, used against an account the
  ///    backend has since switched off), and
  ///  - a refresh that comes back with the same code (the path taken when
  ///    the access token had already expired too).
  ///
  /// It may therefore be raised more than once for a single deactivation --
  /// once per request in a concurrent burst. That is handled on the
  /// receiving side rather than latched here: `AuthBloc`'s
  /// `AccountDeactivated` handler is `droppable()`, so a burst collapses
  /// into one purge, and after the first one the vault is empty, so
  /// `AuthInterceptor` stops stamping tokens and later 401s never reach
  /// this branch at all. A latch here would instead have to guess when a
  /// *new* session has started in the same process (after a re-login) to
  /// know when to re-arm.
  final void Function() _onAccountDeactivated;

  /// The single in-flight refresh, or `null` when none is running. See
  /// [_refreshOnce] for the assignment ordering this field depends on.
  Future<SessionTokens>? _inFlight;
  int _logoutGeneration = 0;
  bool _loggingOut = false;

  /// Drain the current rotation before reading the token to revoke. Keep
  /// further 401s from starting another rotation until local clearing ends.
  Future<void> duringLogout(Future<void> Function() revokeAndClear) async {
    if (_loggingOut) return;
    _loggingOut = true;
    _logoutGeneration++;
    try {
      try {
        await _inFlight;
      } catch (_) {
        // The original request handles refresh failure. Logout must still clear.
      }
      await revokeAndClear();
    } finally {
      _loggingOut = false;
    }
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final generation = _logoutGeneration;
    if (_loggingOut ||
        err.requestOptions.extra['customerSessionRequest'] == true ||
        err.response?.statusCode != 401) {
      handler.next(err);
      return;
    }

    final stamped = err.requestOptions.extra[authAccessTokenExtraKey];
    if (stamped is! String) {
      // The request never carried an access token -- login, or anything
      // sent while logged out. Refreshing would be nonsense and would turn
      // "wrong password" into "session expired".
      handler.next(err);
      return;
    }

    final incoming = ErrorMapper.map(err);
    if (incoming.code == accountDeactivatedCode) {
      // Terminal: no token swap can fix a switched-off account, so this
      // never reaches the refresh path below. The local session is cleared
      // here rather than left to the purge alone, so a live refresh token
      // does not survive on the device if the signal below is dropped (a
      // closed bloc, a purge that throws part-way).
      await _clearSessionQuietly();
      _signalQuietly(_onAccountDeactivated);
      handler.reject(_rejection(err, incoming));
      return;
    }

    final session = await _vault.readSession();
    if (session == null || _loggingOut || generation != _logoutGeneration) {
      // No session left to refresh: either the vault failed to decrypt (it
      // reports that as "logged out" by design) or an earlier 401 in this
      // same burst already hard-logged us out. Passing through keeps the
      // logout signal firing exactly once.
      handler.next(err);
      return;
    }

    if (session.accessToken != stamped) {
      // GUARD 1 -- staleness. Someone already rotated the token after this
      // request went out; the 401 is stale, not a real expiry.
      await _replay(err, session.accessToken, handler);
      return;
    }

    // GUARD 2 -- single-flight.
    final SessionTokens refreshed;
    try {
      refreshed = await _refreshOnce();
    } catch (error) {
      _rejectFailedRefresh(err, error, handler);
      return;
    }

    if (_loggingOut || generation != _logoutGeneration) {
      handler.next(err);
      return;
    }
    await _replay(err, refreshed.accessToken, handler);
  }

  /// Returns the in-flight refresh, starting one only if none is running.
  ///
  /// The ordering here is the entire point: [_refreshAndPersist] is invoked
  /// and its future assigned to [_inFlight] with **no `await` between the
  /// null check and the assignment**, so the whole decision runs in one
  /// uninterruptible turn of the event loop. Any concurrent caller therefore
  /// observes either "no flight, and I am the one starting it" or "a flight
  /// is already running, join it" -- never "no flight" twice.
  Future<SessionTokens> _refreshOnce() {
    final inFlight = _inFlight;
    if (inFlight != null) return inFlight;

    final started = _runFlight();
    _inFlight = started;

    // Release the slot once the flight settles, either way. Attaching an
    // error handler here also means a failed refresh is never an unhandled
    // async error, no matter how the awaiting requests are cancelled. The
    // identity check keeps a late callback from clearing a newer flight.
    unawaited(
      started.then<void>(
        (_) => _clearInFlight(started),
        onError: (Object _, StackTrace _) => _clearInFlight(started),
      ),
    );

    return started;
  }

  /// The entire critical section, run **exactly once per flight** no matter
  /// how many 401s joined it: the refresh round trip, the write that makes
  /// its result visible to the staleness guard, and -- when the server
  /// rejects the refresh token -- the single hard logout that implies.
  ///
  /// The logout lives here rather than in each awaiting caller on purpose.
  /// Letting every joined caller decide for itself makes "exactly once" a
  /// side effect of the first caller's `clearSession()` emptying the vault
  /// so the others bail at the no-session guard -- which stops being true in
  /// both of the ways this class already has to survive: overlapping handler
  /// bodies (dio releases the error-queue slot on `CancelToken` cancellation
  /// without completing the handler, so N callers can be past their vault
  /// read and awaiting the same flight), and a `clearSession()` that throws,
  /// leaving the old token readable for everyone behind it. Here it is
  /// structural: one flight body, one clear, one signal.
  Future<SessionTokens> _runFlight() async {
    try {
      final refreshed = await _refresher.refresh();
      await _vault.saveSession(
        accessToken: refreshed.accessToken,
        refreshToken: refreshed.refreshToken,
        accessExpiresAt: refreshed.accessExpiresAt,
      );
      return refreshed;
    } catch (error) {
      final failure = _asAppException(error);
      if (failure is UnauthorizedException) {
        await _abandonSession(failure);
      }
      // Every awaiting caller still sees the original failure and shapes its
      // own rejection from it -- only the session-wide side effects are
      // centralized here.
      rethrow;
    }
  }

  /// The one hard logout per failed flight.
  Future<void> _abandonSession(UnauthorizedException failure) async {
    // The refresh token is dead (`SESSION_REVOKED`, `SESSION_EXPIRED`,
    // `SESSION_INVALID_TOKEN`, deactivated account, ...). Whatever is left
    // in the vault is unusable.
    await _clearSessionQuietly();

    // A deactivated account deliberately does not raise the generic expiry
    // signal: that one drives an ordinary logout, while this branch needs
    // the stronger purge. Raising both would race a plain logout against
    // the purge and could leave local data behind on a deactivated
    // account's device -- so exactly one of the two fires, never both.
    if (failure.code == accountDeactivatedCode) {
      _signalQuietly(_onAccountDeactivated);
    } else {
      _signalQuietly(_onSessionExpired);
    }
  }

  void _clearInFlight(Future<SessionTokens> started) {
    if (identical(_inFlight, started)) {
      _inFlight = null;
    }
  }

  /// Re-sends the failed request with [accessToken] and resolves the
  /// original call with the result, so callers never learn a 401 happened.
  Future<void> _replay(
    DioException err,
    String accessToken,
    ErrorInterceptorHandler handler,
  ) async {
    final Response<dynamic> response;
    try {
      response = await _replayClient.fetch<dynamic>(
        _replayOptions(err.requestOptions, accessToken),
      );
    } catch (error, stackTrace) {
      // A replay that fails again (including a second 401) is reported as
      // it is. It cannot re-enter this interceptor -- [_replayClient] does
      // not carry it -- so there is no refresh/replay loop to break out of.
      handler.reject(
        error is DioException
            ? error
            : DioException(
                requestOptions: err.requestOptions,
                error: error,
                stackTrace: stackTrace,
              ),
      );
      return;
    }

    // Outside the catch on purpose: dio throws `StateError` on a
    // double-completed handler, and resolving inside the block above would
    // route that into `reject`, which throws again and escapes uncaught.
    handler.resolve(response);
  }

  RequestOptions _replayOptions(RequestOptions original, String accessToken) {
    final data = original.data;
    // Copied rather than mutated in place, so the failed request's options
    // stay a faithful record of what actually went out (a logging
    // interceptor downstream still sees the token that got the 401), and
    // `copyWith` hands back fresh `headers`/`extra` maps to stamp.
    //
    // A `FormData` is single-use: sending it finalizes its stream and dio
    // throws on a second send, so a multipart replay needs a fresh copy of
    // the body. `clone()` preserves the boundary, keeping the copied
    // content-type and content-length headers valid.
    final options = original.copyWith(
      data: data is FormData ? data.clone() : data,
    );

    // The token is stamped explicitly rather than left to [AuthInterceptor]:
    // the replay client has no interceptors, and pinning the exact token
    // this handler decided on removes any chance of picking up a different
    // one between the decision and the send.
    options.headers['Authorization'] = 'Bearer $accessToken';
    options.extra[authAccessTokenExtraKey] = accessToken;
    return options;
  }

  /// Shapes one caller's rejection from a failed flight. Carries no session
  /// side effects -- [_runFlight] already raised those exactly once.
  ///
  /// Only an [UnauthorizedException] -- the server actually rejecting the
  /// refresh token -- means the session is gone. A transport failure
  /// (offline, timeout, 5xx) proves nothing about the session's validity,
  /// and this is an offline-first app: logging a coach out over a
  /// connectivity blip, or logging out every coach at once over one bad
  /// deploy of the refresh endpoint, is a far worse failure than surfacing a
  /// network error.
  ///
  /// A [StorageException] from persisting a *successful* refresh lands in
  /// the same transient branch, and self-corrects: the vault still holds the
  /// token the server has now revoked, so the next 401 refreshes again, gets
  /// the server's own `SESSION_REVOKED` verdict, and logs out properly --
  /// one round trip instead of a logout triggered by a disk hiccup.
  void _rejectFailedRefresh(
    DioException err,
    Object error,
    ErrorInterceptorHandler handler,
  ) {
    final failure = _asAppException(error);

    if (failure is! UnauthorizedException) {
      handler.reject(
        DioException(
          requestOptions: err.requestOptions,
          error: failure,
          message:
              'Token refresh failed before the server could rule on the '
              'session (${failure.runtimeType})',
        ),
      );
      return;
    }

    handler.reject(_rejection(err, failure));
  }

  Future<void> _clearSessionQuietly() async {
    try {
      await _vault.clearSession();
    } catch (_) {
      // Best effort, and deliberately catching everything rather than just
      // AppException: TokenVault only converts PlatformException, so a
      // MissingPluginException (or anything else the platform channel
      // throws) would otherwise escape and abort the logout. The logout
      // still has to be reported -- leaving the caller believing it is
      // authenticated would be worse than a failed delete.
    }
  }

  void _signalQuietly(void Function() signal) {
    try {
      signal();
    } catch (_) {
      // A listener that throws (e.g. an already-closed bloc) must not
      // swallow the rejection the caller is waiting on.
    }
  }

  static AppException _asAppException(Object error) {
    if (error is AppException) return error;
    if (error is DioException) return ErrorMapper.map(error);
    return UnknownException(debugMessage: error.toString());
  }

  /// Wraps [failure] so it survives to the repository layer: [ErrorMapper]
  /// hands back a `DioException.error` that is already an [AppException]
  /// untouched, which is how the backend's `code` reaches `AuthBloc` instead
  /// of being re-derived from whatever body the original 401 happened to
  /// carry.
  static DioException _rejection(DioException err, AppException failure) =>
      DioException(
        requestOptions: err.requestOptions,
        response: err.response,
        type: DioExceptionType.badResponse,
        error: failure,
        stackTrace: err.stackTrace,
        message: err.message,
      );
}
