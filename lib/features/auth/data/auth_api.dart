import 'package:dio/dio.dart';
import 'package:scripe_coach/core/network/api_client.dart';
import 'package:scripe_coach/core/network/error_mapper.dart';
import 'package:scripe_coach/features/auth/data/customer_session_response.dart';
import 'package:scripe_coach/features/auth/data/models/login_request.dart';
import 'package:scripe_coach/features/auth/data/models/login_response.dart';
import 'package:uuid/uuid.dart';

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

  /// Revoke the current refresh token. The API permits anonymous logout
  /// and enforces replay protection when the app attaches a bearer token.
  Future<void> logout(String refreshToken) async {
    try {
      await _apiClient.dio.post<void>(
        '/auth/customer-account/logout',
        data: {'refreshToken': refreshToken},
        options: _sessionOptions(),
      );
    } on DioException catch (error) {
      throw ErrorMapper.map(error);
    }
  }

  // Login, MFA and logout must never be replayed with stale credentials.
  Options _sessionOptions() => Options(
    extra: {'customerSessionRequest': true},
    headers: {
      'X-Request-Timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
      'X-Request-Nonce': const Uuid().v4(),
    },
  );

  Future<LoginResponse> _post(String path, Map<String, dynamic> data) async {
    final Response<Map<String, dynamic>> response;
    try {
      response = await _apiClient.dio.post<Map<String, dynamic>>(
        path,
        data: data,
        options: _sessionOptions(),
      );
    } on DioException catch (error) {
      throw ErrorMapper.map(error);
    }
    return decodeCustomerSession(response, allowChallenge: true);
  }
}
