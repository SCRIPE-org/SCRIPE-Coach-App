import 'package:dio/dio.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/network/api_client.dart';
import 'package:scripe_coach/core/network/error_mapper.dart';
import 'package:scripe_coach/features/auth/data/models/login_request.dart';
import 'package:scripe_coach/features/auth/data/models/login_response.dart';

/// Customer account sign-in, second-factor verification and sign-out.
/// The backend CustomerAccountAuthController owns these routes. Refresh
/// uses a separate client so a failed refresh cannot trigger itself.
class AuthApi {
  const AuthApi(this._apiClient);

  final ApiClient _apiClient;

  /// `POST /auth/customer-account/login` (`CustomerAccountAuthController.cs`).
  ///
  /// Returns a [LoginResponse] whose [LoginResponse.requires2fa] is `true`
  /// with empty tokens when the account has 2FA enabled -- call
  /// [submit2fa] next with the same credentials, not this again.
  Future<LoginResponse> login(LoginRequest request) =>
      _post('/auth/customer-account/login', request.toJson());

  /// `POST /auth/customer-account/2fa/verify` (`CustomerAccountAuthController.cs`), backed by
  /// `Verify2FARequest` (`TwoFactorDtos.cs`: `record Verify2FARequest(string
  /// Identifier, string Password, string Code, string? TenantId = null)`).
  ///
  /// Re-sends [identifier] (username or email) and [password] alongside
  /// [code] -- `VerifyCustomerAccount2FACommandHandler.Handle` re-validates the
  /// credentials before checking the TOTP/backup code ("Prevent probing"),
  /// so this is not a code-only call. `tenantId` is an admin-multi-tenant
  /// parameter with no coach equivalent (see class doc) and is not exposed
  /// here.
  Future<LoginResponse> submit2fa({
    required String identifier,
    required String password,
    required String code,
  }) => _post('/auth/customer-account/2fa/verify', {
    'identifier': identifier,
    'password': password,
    'code': code,
  });

  /// `POST /auth/customer-account/logout` (`CustomerAccountAuthController.cs`), requires an
  /// authenticated request (`[Authorize]`) -- `AuthInterceptor` stamps the
  /// bearer token from whatever session is currently in the vault. Body is
  /// `RefreshTokenRequest` (`RefreshTokenRequest.cs`: `record
  /// RefreshTokenRequest([Required] string RefreshToken)`); the backend
  /// revokes that specific refresh token server-side and always answers
  /// `204 No Content`.
  Future<void> logout(String refreshToken) async {
    try {
      await _apiClient.dio.post<void>(
        '/auth/customer-account/logout',
        data: {'refreshToken': refreshToken},
      );
    } on DioException catch (error) {
      throw ErrorMapper.map(error);
    }
  }

  Future<LoginResponse> _post(String path, Map<String, dynamic> data) async {
    final Response<Map<String, dynamic>> response;
    try {
      response = await _apiClient.dio.post<Map<String, dynamic>>(
        path,
        data: data,
      );
    } on DioException catch (error) {
      throw ErrorMapper.map(error);
    }
    return _parseLoginResponse(response.data);
  }
}

/// Parses a `TokenResponse` body into a [LoginResponse], converting a
/// missing/malformed body into a typed [ServerException] instead of letting
/// a raw parse error (e.g. `DateTime.parse` throwing a [TypeError] on a
/// missing `expiresAt`) escape uncaught. A 200 with a body the backend's own
/// contract doesn't match is a server-side problem, not a transport one, so
/// it never reaches the `on DioException` handling above -- it needs its
/// own mapping to keep this class's "every method throws [AppException]"
/// promise honest. Deliberately broad (`catch (error)`, not just
/// `FormatException`/`TypeError`) since json_serializable's generated
/// `fromJson` can throw either, depending on which field is missing or the
/// wrong shape.
LoginResponse _parseLoginResponse(Map<String, dynamic>? data) {
  try {
    return LoginResponse.fromJson(data ?? const <String, dynamic>{});
  } catch (error) {
    throw ServerException(debugMessage: 'Malformed auth response body: $error');
  }
}
