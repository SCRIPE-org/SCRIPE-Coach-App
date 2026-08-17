import 'package:dio/dio.dart';
import 'package:scripe_coach/core/network/api_client.dart';
import 'package:scripe_coach/core/network/error_mapper.dart';
import 'package:scripe_coach/features/auth/data/models/login_request.dart';
import 'package:scripe_coach/features/auth/data/models/login_response.dart';

/// Thin HTTP wrapper over the coach-facing auth endpoints on
/// `UserAuthController`
/// (`SCRIPE-Backend/src/Host/API/Controllers/Auth/UserAuthController.cs`) --
/// the coach app's counterpart to the admin console's `AdminAuthController`,
/// never that one.
///
/// Every method throws a typed [AppException] (via [ErrorMapper]) rather
/// than returning a `Result` -- this class *is* the "network layer" the
/// rest of the app's error taxonomy is written to sit above (see
/// [ErrorMapper]'s doc comment), matching the established pattern in
/// `RefreshInterceptor` / `AuthTokenRefresher.refresh()`. Callers above this
/// (the coming `AuthBloc`, Task 14) catch and branch on `AppException.code`.
///
/// ## Two methods the brief asked for that are deliberately absent
///
/// `selectWorkspace(id)` and `changePassword(old, new)` are not implemented
/// here because **no such coach-facing endpoint exists on this backend**,
/// confirmed by exhaustive search, not just absence from this controller:
///
/// - **Workspace selection** (`RequiresWorkspaceSelection` /
///   `AvailableWorkspaces` on `TokenResponse`) is populated only by the
///   *admin* login/SSO handlers (`AdminLoginCommandHandler`,
///   `ProcessOidcCallbackCommand`, `VerifyMagicLinkLoginCommandHandler`,
///   `VerifyPhoneOtpLoginCommandHandler`, ...) for admins who match
///   multiple tenants. A coach (`User`) has exactly one `TenantId`
///   (`UserLoginCommandHandler.cs`: `GenerateUserToken(user.Id,
///   user.Username, user.TenantId)`) -- there is no multi-workspace
///   concept for a coach account to select between. `WorkspacesController`
///   is an unrelated admin-console navigation feature (the "Nexus
///   dual-rail layout" menu config), not this.
/// - **Authenticated change-password** (old password + new password, while
///   logged in) exists only for admins: `PUT
///   /api/v1/admins/{id}/change-password` via
///   `ChangeAdminPasswordCommandHandler`, gated by
///   `Admin.MustChangePassword` -- a field that does not exist on the
///   `User` entity at all (`Identity.Domain.Entities.User.cs` has no such
///   property; `Identity.Domain.Entities.Admin.cs` does). `UsersController`'s
///   `PUT /{id}` is `[AdminOnly]` (an admin editing a coach's profile
///   fields) and carries no password field either way. The only
///   password-change surface for a coach is the **unauthenticated**
///   forgot-password pair already on `UserAuthController` (`POST
///   /auth/user/request-password-reset` + `POST /auth/user/reset-password`,
///   email + OTP code + new password) -- a different shape (no old
///   password, no active session) that does not match
///   `changePassword(old, new)` and was not added speculatively.
///
/// If either capability is added to this app's scope, it needs a real
/// backend endpoint first; adding a method here ahead of one would be
/// exactly the "invent a shape that doesn't exist" this task's brief
/// warned against. See `task-13-report.md` for the full evidence trail.
class AuthApi {
  const AuthApi(this._apiClient);

  final ApiClient _apiClient;

  /// `POST /auth/user/login` (`UserAuthController.cs`).
  ///
  /// Returns a [LoginResponse] whose [LoginResponse.requires2fa] is `true`
  /// with empty tokens when the account has 2FA enabled -- call
  /// [submit2fa] next with the same credentials, not this again.
  Future<LoginResponse> login(LoginRequest request) =>
      _post('/auth/user/login', request.toJson());

  /// `POST /auth/user/2fa/verify` (`UserAuthController.cs`), backed by
  /// `Verify2FARequest` (`TwoFactorDtos.cs`: `record Verify2FARequest(string
  /// Identifier, string Password, string Code, string? TenantId = null)`).
  ///
  /// Re-sends [identifier] (username or email) and [password] alongside
  /// [code] -- `VerifyUser2FACommandHandler.Handle` re-validates the
  /// credentials before checking the TOTP/backup code ("Prevent probing"),
  /// so this is not a code-only call. `tenantId` is an admin-multi-tenant
  /// parameter with no coach equivalent (see class doc) and is not exposed
  /// here.
  Future<LoginResponse> submit2fa({
    required String identifier,
    required String password,
    required String code,
  }) => _post('/auth/user/2fa/verify', {
    'identifier': identifier,
    'password': password,
    'code': code,
  });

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

  Future<LoginResponse> _post(String path, Map<String, dynamic> data) async {
    try {
      final response = await _apiClient.dio.post<Map<String, dynamic>>(
        path,
        data: data,
      );
      return LoginResponse.fromJson(response.data ?? const <String, dynamic>{});
    } on DioException catch (error) {
      throw ErrorMapper.map(error);
    }
  }
}
