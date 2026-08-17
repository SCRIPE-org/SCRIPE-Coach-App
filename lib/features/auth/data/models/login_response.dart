import 'package:json_annotation/json_annotation.dart';

part 'login_response.g.dart';

/// Mirrors the real backend response DTO
/// (`Identity.Application.DTOs.Auth.TokenResponse`,
/// `SCRIPE-Backend/src/Modules/Identity/Identity.Application/DTOs/Auth/TokenResponse.cs:6-45`),
/// returned as-is (200 OK) by every coach-facing auth endpoint that issues
/// tokens: `POST /auth/user/login`, `POST /auth/user/2fa/verify`, and
/// `POST /auth/user/refresh` (`UserAuthController.cs:44-58`, `393-402`,
/// `295-308`).
///
/// `TokenResponse` is **shared** between the coach (`User`) and admin auth
/// flows -- every field below is real and genuinely present on the wire.
/// But three coach-side handlers were read in full
/// (`UserLoginCommandHandler.Handle`, `VerifyUser2FACommandHandler.Handle`,
/// and the `User` branch of `RefreshTokenCommandHandler.Handle`) and none
/// of them ever set [mustChangePassword], [subscriptionStatus],
/// [gracePhase], [requiresWorkspaceSelection], or [availableWorkspaces] --
/// those five are populated only by the *admin* login/refresh/2FA/SSO
/// handlers (`AdminLoginCommandHandler`, `Verify2FACommandHandler`,
/// `RefreshTokenCommandHandler`'s `Admin` branch, `ProcessOidcCallbackCommand`,
/// `AuthenticateExternalSamlUserCommand`, ...) and by the `MustChangePassword`
/// flag that only exists on the `Admin` entity, never on `User`. For a
/// coach login these five fields are present-but-always-false/null today --
/// modeled here (rather than dropped) so this DTO stays wire-accurate if
/// the backend ever does grow a coach equivalent, but callers (`AuthBloc`,
/// Task 14) should not expect to ever observe them non-default from this
/// endpoint family as things stand. See task-13-report.md for the full
/// evidence trail.
///
/// Two fields the brief assumed exist on this DTO do not, on the real
/// backend, and are deliberately **not** modeled:
///
/// - `isLocked` / `isDisabled` at the top level: a locked or deactivated
///   *account* never reaches a 200 response at all -- both are HTTP 401s
///   with `errorCode` `AUTH_ACCOUNT_LOCKED` / `AUTH_ACCOUNT_DEACTIVATED`
///   (`Core.Application.Localization.ErrorCodes.cs:26,233`), which
///   `AuthApi` surfaces as a thrown `UnauthorizedException(code: ...)`
///   (via `ErrorMapper`), not a boolean on this class.
/// - `subscriptionGrace: bool`: the real field is `gracePhase: string?`
///   (`Warning`/`Reduced`/`Fallback`/`Expired`, or absent). Callers that
///   want a boolean should test `gracePhase != null`.
@JsonSerializable()
class LoginResponse {
  const LoginResponse({
    this.accessToken = '',
    this.refreshToken = '',
    required this.accessExpiresAt,
    this.requires2fa = false,
    this.staySignedIn = false,
    this.mustChangePassword = false,
    this.subscriptionStatus,
    this.gracePhase,
    this.requiresWorkspaceSelection = false,
    this.availableWorkspaces = const <WorkspaceSummary>[],
  });

  /// Empty string (never null, never absent -- `TokenResponse.AccessToken`
  /// is a non-nullable `string`) when [requires2fa] is true: the backend
  /// issues no tokens until the second factor is verified.
  @JsonKey(defaultValue: '')
  final String accessToken;

  /// Same empty-not-null contract as [accessToken] when [requires2fa].
  @JsonKey(defaultValue: '')
  final String refreshToken;

  @JsonKey(name: 'expiresAt')
  final DateTime accessExpiresAt;

  @JsonKey(name: 'requires2FA', defaultValue: false)
  final bool requires2fa;

  @JsonKey(defaultValue: false)
  final bool staySignedIn;

  /// Always `false` for a coach login/2FA-verify/refresh response -- see
  /// class doc. Modeled for wire accuracy, not because this endpoint
  /// family can set it true today.
  @JsonKey(defaultValue: false)
  final bool mustChangePassword;

  /// Always absent (-> `null`) for a coach response -- see class doc.
  final String? subscriptionStatus;

  /// Always absent (-> `null`) for a coach response -- see class doc.
  /// `Warning` / `Reduced` / `Fallback` / `Expired` when a tenant's
  /// subscription is in its past-due grace period (admin flows only,
  /// today).
  final String? gracePhase;

  /// Always `false` for a coach response -- see class doc. When `true`
  /// (admin multi-tenant login only, today) no tokens are issued and
  /// [availableWorkspaces] carries the picker options instead.
  @JsonKey(defaultValue: false)
  final bool requiresWorkspaceSelection;

  /// Always empty for a coach response -- see class doc. Missing or `null`
  /// values in JSON decode to the `const <WorkspaceSummary>[]` constructor
  /// default above (json_serializable derives this automatically for a
  /// `const`-literal-defaulted list; an explicit `@JsonKey(defaultValue:)`
  /// here would just duplicate it).
  final List<WorkspaceSummary> availableWorkspaces;

  factory LoginResponse.fromJson(Map<String, dynamic> json) =>
      _$LoginResponseFromJson(json);

  Map<String, dynamic> toJson() => _$LoginResponseToJson(this);
}

/// Mirrors `Identity.Application.DTOs.Auth.WorkspaceChoiceDto`
/// (`TokenResponse.cs:51-91`), a workspace-picker entry returned inside
/// [LoginResponse.availableWorkspaces]. Field names are renamed from the
/// backend's admin-multi-tenant vocabulary (`tenantId`/`tenantName`) to
/// the generic `id`/`name` the brief specifies, via [JsonKey] -- the JSON
/// keys read/written are the real backend ones; only the Dart-side
/// identifiers differ.
///
/// No coach code path populates this today (see [LoginResponse] doc) --
/// modeled for forward compatibility and because the brief's `AuthBloc`
/// contract (Task 14) names it explicitly.
@JsonSerializable()
class WorkspaceSummary {
  const WorkspaceSummary({
    required this.id,
    required this.name,
    this.isLocked = false,
    this.isDisabled = false,
  });

  @JsonKey(name: 'tenantId')
  final String id;

  @JsonKey(name: 'tenantName')
  final String name;

  final bool isLocked;

  final bool isDisabled;

  factory WorkspaceSummary.fromJson(Map<String, dynamic> json) =>
      _$WorkspaceSummaryFromJson(json);

  Map<String, dynamic> toJson() => _$WorkspaceSummaryToJson(this);
}
