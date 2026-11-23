import 'package:dio/dio.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/network/api_client.dart';
import 'package:scripe_coach/core/network/error_mapper.dart';
import 'package:scripe_coach/features/auth/data/models/confirm_two_factor_response.dart';
import 'package:scripe_coach/features/auth/data/models/enable_two_factor_result.dart';
import 'package:scripe_coach/features/auth/data/models/login_request.dart';
import 'package:scripe_coach/features/auth/data/models/login_response.dart';
import 'package:scripe_coach/features/auth/data/models/password_policy.dart';

/// Thin HTTP wrapper over the coach-facing auth endpoints on
/// `UserAuthController`
/// (`SCRIPE-Backend/src/Host/API/Controllers/Auth/UserAuthController.cs` and
/// its partial files) -- the coach app's counterpart to `AdminAuthController`,
/// never that one.
///
/// Every method throws a typed [AppException] (via [ErrorMapper]) rather
/// than returning a `Result` -- this class *is* the network layer that the
/// app's error taxonomy sits above, matching `RefreshInterceptor` /
/// `AuthTokenRefresher.refresh()`. Callers above this (`AuthBloc`,
/// `PasswordRecoveryBloc`, `ChangePasswordBloc`) catch and branch on
/// [AppException] subtypes and backend `code` values.
///
/// ## Coach Auth & Password Lifecycle Scope
///
/// - **Single-tenant coach accounts:** Workspace selection
///   (`RequiresWorkspaceSelection` / `AvailableWorkspaces` on `TokenResponse`)
///   remains admin-only because every coach (`User`) belongs to a single
///   `TenantId`.
/// - **Password recovery, policy, and authenticated rotation parity:** Exposes
///   [getPasswordPolicy], [requestPasswordReset], [resetPassword],
///   [changePassword] (`POST /auth/user/change-password`), and
///   [forceChangePassword] (`POST /auth/user/force-change-password`, used
///   when `User.MustChangePassword` / JWT `mcp=true` is set; note the admin
///   endpoint is `POST /api/v1/admins/{id}/change-password`, not `PUT`).
/// - **Mandatory 2FA enrollment parity:** Exposes [enable2fa] and
///   [confirm2fa] to complete `mfa_enroll=true` onboarding before full API
///   access is granted.
class AuthApi {
  const AuthApi(this._apiClient);

  final ApiClient _apiClient;

  /// `POST /auth/user/login` (`UserAuthController.cs`).
  ///
  /// Returns a [LoginResponse] whose [LoginResponse.requires2fa] is `true`
  /// with empty tokens and a single-use [LoginResponse.twoFactorPendingToken]
  /// when 2FA is enabled -- call [submit2fa] next, not this again.
  Future<LoginResponse> login(LoginRequest request) => _postModel(
    '/auth/user/login',
    data: request.toJson(),
    fromJson: LoginResponse.fromJson,
    label: 'auth response',
  );

  /// `POST /auth/user/2fa/verify` (`UserAuthController.cs`), backed by
  /// `Verify2FARequest` (`TwoFactorPendingToken`, `Code`, optional
  /// `StaySignedIn`). Redeems the single-use pending ticket issued by
  /// [login] without retaining or resubmitting a plaintext password.
  Future<LoginResponse> submit2fa({
    required String twoFactorPendingToken,
    required String code,
    bool? staySignedIn,
  }) => _postModel(
    '/auth/user/2fa/verify',
    data: {
      'twoFactorPendingToken': twoFactorPendingToken,
      'code': code,
      'staySignedIn': ?staySignedIn,
    },
    fromJson: LoginResponse.fromJson,
    label: 'auth response',
  );

  /// `GET /auth/user/password-policy` (`UserAuthController`).
  ///
  /// Allows anonymous resolution by [tenantId] or [tenantCode] during forgot
  /// password, or resolves from the authenticated caller's `TenantId` claim.
  Future<PasswordPolicy> getPasswordPolicy({
    String? tenantId,
    String? tenantCode,
  }) async {
    final Response<Map<String, dynamic>> response;
    try {
      response = await _apiClient.dio.get<Map<String, dynamic>>(
        '/auth/user/password-policy',
        queryParameters: {'tenantId': ?tenantId, 'tenantCode': ?tenantCode},
      );
    } on DioException catch (error) {
      throw ErrorMapper.map(error);
    }
    return _parseModel(
      response.data,
      PasswordPolicy.fromJson,
      'password policy response',
    );
  }

  /// `POST /auth/user/request-password-reset` (`202 Accepted`).
  Future<void> requestPasswordReset({required String email}) async {
    try {
      await _apiClient.dio.post<void>(
        '/auth/user/request-password-reset',
        data: {'email': email},
      );
    } on DioException catch (error) {
      throw ErrorMapper.map(error);
    }
  }

  /// `POST /auth/user/reset-password` (`204 No Content`).
  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    try {
      await _apiClient.dio.post<void>(
        '/auth/user/reset-password',
        data: {'email': email, 'code': code, 'newPassword': newPassword},
      );
    } on DioException catch (error) {
      throw ErrorMapper.map(error);
    }
  }

  /// `POST /auth/user/change-password` (`200 OK` `TokenResponse`).
  ///
  /// Rotates the authenticated coach's active session in-place so the device
  /// receives fresh tokens cleanly without tearing down its own session.
  Future<LoginResponse> changePassword({
    required String currentPassword,
    required String newPassword,
    String? twoFactorCode,
    String? refreshToken,
  }) => _postModel(
    '/auth/user/change-password',
    data: {
      'currentPassword': currentPassword,
      'newPassword': newPassword,
      'twoFactorCode': ?twoFactorCode,
      'refreshToken': ?refreshToken,
    },
    fromJson: LoginResponse.fromJson,
    label: 'auth response',
  );

  /// `POST /auth/user/force-change-password` (`200 OK` `TokenResponse`).
  ///
  /// Redeems an `mcp=true` restricted session so the coach sets a permanent
  /// password and clears `MustChangePassword`.
  Future<LoginResponse> forceChangePassword({
    required String newPassword,
    required String confirmPassword,
    String? refreshToken,
  }) => _postModel(
    '/auth/user/force-change-password',
    data: {
      'newPassword': newPassword,
      'confirmPassword': confirmPassword,
      'refreshToken': ?refreshToken,
    },
    fromJson: LoginResponse.fromJson,
    label: 'auth response',
  );

  /// `POST /auth/user/2fa/enable` (`200 OK` `Enable2FAResult`).
  Future<EnableTwoFactorResult> enable2fa() => _postModel(
    '/auth/user/2fa/enable',
    fromJson: EnableTwoFactorResult.fromJson,
    label: '2FA setup response',
  );

  /// `POST /auth/user/2fa/confirm` (`200 OK`).
  Future<ConfirmTwoFactorResponse> confirm2fa({required String code}) =>
      _postModel(
        '/auth/user/2fa/confirm',
        data: {'code': code},
        fromJson: ConfirmTwoFactorResponse.fromJson,
        label: '2FA confirmation response',
      );

  /// `POST /auth/user/logout` (`UserAuthController.cs`), requires an
  /// authenticated request (`[Authorize]`) -- `AuthInterceptor` stamps the
  /// bearer token from whatever session is currently in the vault. Body is
  /// `RefreshTokenRequest` (`RefreshTokenRequest.cs`: `record
  /// RefreshTokenRequest([Required] string RefreshToken)`); the backend
  /// revokes that specific refresh token server-side and always answers
  /// `204 No Content`.
  Future<void> logout(String refreshToken) async {
    try {
      await _apiClient.dio.post<void>(
        '/auth/user/logout',
        data: {'refreshToken': refreshToken},
      );
    } on DioException catch (error) {
      throw ErrorMapper.map(error);
    }
  }

  Future<T> _postModel<T>(
    String path, {
    Map<String, dynamic>? data,
    required T Function(Map<String, dynamic>) fromJson,
    required String label,
  }) async {
    final Response<Map<String, dynamic>> response;
    try {
      response = await _apiClient.dio.post<Map<String, dynamic>>(
        path,
        data: data,
      );
    } on DioException catch (error) {
      throw ErrorMapper.map(error);
    }
    return _parseModel(response.data, fromJson, label);
  }
}

/// Parses a JSON response body into [T], converting a missing or malformed
/// body into a typed [ServerException] instead of letting a raw parse error
/// escape uncaught.
T _parseModel<T>(
  Map<String, dynamic>? data,
  T Function(Map<String, dynamic>) fromJson,
  String label,
) {
  try {
    return fromJson(data ?? const <String, dynamic>{});
  } catch (error) {
    throw ServerException(debugMessage: 'Malformed $label body: $error');
  }
}
