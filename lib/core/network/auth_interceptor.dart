import 'package:dio/dio.dart';
import 'package:scripe_coach/core/auth/token_vault.dart';

/// `RequestOptions.extra` key holding the access token a request was
/// actually sent with.
///
/// Written by [AuthInterceptor] on the way out, read back by
/// `RefreshInterceptor`'s staleness guard on a 401. It lives here, next to
/// the only writer, so the two sides can never drift apart: a renamed key
/// would make the staleness guard read `null` and silently degrade into
/// "refresh on every 401" -- the exact behavior this app's zero-grace token
/// rotation punishes with a spurious logout.
const String authAccessTokenExtraKey = 'auth_access_token';

/// Stamps every outgoing request with:
///
/// - `Authorization: Bearer <access token>`, when the vault currently holds
///   a session -- silently omitted (never a thrown error) when it doesn't,
///   since plenty of endpoints (login, refresh) are unauthenticated by
///   design and a missing session on an authenticated endpoint is the
///   backend's 401 to raise, not this interceptor's.
/// - `options.extra['auth_access_token']` set to that same access token
///   whenever it's injected. `RefreshInterceptor` (Task 11) reads this back
///   to tell a genuinely-stale token apart from one that was already
///   rotated by a concurrent refresh -- see its staleness guard.
/// - `Accept-Language`, read fresh from [localeTag] on every request (not
///   cached at construction) since the user can switch locale mid-session.
///   This is the *only* culture provider this backend recognizes -- there
///   is no other locale mechanism (query param, custom header, etc.).
///
/// Tenant identity is deliberately **not** handled here: it rides inside
/// the access token's JWT claims on this backend, never a request header,
/// so there is nothing for this interceptor to stamp for it.
class AuthInterceptor extends Interceptor {
  AuthInterceptor(this._vault, {required this.localeTag});

  final TokenVault _vault;

  /// Returns the current locale tag (e.g. `en`, `ar`) for `Accept-Language`.
  /// Called fresh per request rather than read once at construction.
  final String Function() localeTag;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    options.headers['Accept-Language'] = localeTag();

    final session = await _vault.readSession();
    if (session != null) {
      options.headers['Authorization'] = 'Bearer ${session.accessToken}';
      options.extra[authAccessTokenExtraKey] = session.accessToken;
    }

    handler.next(options);
  }
}
