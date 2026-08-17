import 'package:dio/dio.dart';
import 'package:scripe_coach/core/auth/auth_token_refresher.dart';
import 'package:scripe_coach/core/auth/token_vault.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/network/error_mapper.dart';
import 'package:scripe_coach/features/auth/data/models/login_response.dart';

/// Real HTTP implementation of [AuthTokenRefresher]: `POST /auth/user/refresh`
/// (`UserAuthController.cs`) on a bare [Dio] carrying none of [ApiClient]'s
/// interceptors -- see [AuthTokenRefresher]'s doc comment for why (a
/// refresh call routed back through `AuthInterceptor`/`RefreshInterceptor`
/// would recurse into itself and, separately, deadlock
/// `RefreshInterceptor`'s error queue).
///
/// Reads the refresh token fresh from [TokenVault] inside [refresh] itself
/// on every call, never captured at construction -- the constructor takes
/// the [TokenVault], not a token `String` -- per [AuthTokenRefresher]'s
/// explicit, load-bearing contract.
class HttpAuthTokenRefresher implements AuthTokenRefresher {
  HttpAuthTokenRefresher({required this._dio, required this._vault});

  /// A bare `Dio` -- the composition root must construct this with no
  /// interceptors attached (see class doc). Never `ApiClient.dio`.
  final Dio _dio;
  final TokenVault _vault;

  @override
  Future<SessionTokens> refresh() async {
    final session = await _vault.readSession();
    if (session == null) {
      // Nothing left to refresh -- the vault is already empty (logged out,
      // or a decrypt failure that TokenVault.readSession degrades to
      // null). Reported as the same terminal shape the server would use
      // for a dead token, so RefreshInterceptor's failure handling doesn't
      // need a second case for "there was never anything to send".
      throw const UnauthorizedException(
        code: 'SESSION_INVALID_TOKEN',
        debugMessage: 'No session in the vault to refresh',
      );
    }

    final Response<Map<String, dynamic>> response;
    try {
      response = await _dio.post<Map<String, dynamic>>(
        '/auth/user/refresh',
        data: {'refreshToken': session.refreshToken},
      );
    } on DioException catch (error) {
      // ErrorMapper turns a 401 into UnauthorizedException carrying the
      // real `errorCode` (SESSION_REVOKED / SESSION_EXPIRED /
      // SESSION_INVALID_TOKEN / AUTH_ACCOUNT_DEACTIVATED --
      // RefreshTokenCommandHandler.cs) and any transport failure into
      // NetworkException / TimeoutException / ServerException -- exactly
      // the split AuthTokenRefresher's contract requires.
      throw ErrorMapper.map(error);
    }

    final LoginResponse body;
    try {
      body = LoginResponse.fromJson(response.data ?? const <String, dynamic>{});
    } catch (error) {
      // A 200 with a missing/malformed body (e.g. no `expiresAt`) is a
      // backend contract violation, not a transport failure -- `on
      // DioException` above never fires for it. `RefreshInterceptor` only
      // ever treats `UnauthorizedException` as a hard logout (everything
      // else is transient-and-retryable-next-time), so this must not be an
      // `UnauthorizedException` -- a malformed body proves nothing about
      // the refresh token's validity.
      throw ServerException(
        debugMessage: 'Malformed refresh response body: $error',
      );
    }

    return SessionTokens(
      accessToken: body.accessToken,
      refreshToken: body.refreshToken,
      accessExpiresAt: body.accessExpiresAt,
    );
  }
}
