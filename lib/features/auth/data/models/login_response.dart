import 'package:json_annotation/json_annotation.dart';

part 'login_response.g.dart';

/// Mirrors the real backend response DTO
/// (`Identity.Application.DTOs.Auth.TokenResponse`,
/// `SCRIPE-Backend/src/Modules/Identity/Identity.Application/DTOs/Auth/TokenResponse.cs`),
/// returned (200 OK) by coach-facing auth endpoints that issue tokens or
/// challenges (`POST /auth/user/login`, `POST /auth/user/2fa/verify`,
/// `POST /auth/user/refresh`, `POST /auth/user/change-password`,
/// `POST /auth/user/force-change-password`).
///
/// A coach login can return:
/// - `requires2FA: true` with empty tokens and a single-use
///   [twoFactorPendingToken] (5-minute account-bound ticket redeemed at
///   `POST /auth/user/2fa/verify` without re-sending the password);
/// - tokens with `mustChangePassword: true` (`mcp=true` restricted JWT)
///   requiring password change via `POST /auth/user/force-change-password`;
/// - tokens with `requireMfaEnrollment: true` (`mfa_enroll=true` restricted
///   JWT) requiring 2FA enrollment via `/auth/user/2fa/enable` + `2fa/confirm`;
/// - full tokens when all gates are satisfied.
@JsonSerializable()
class LoginResponse {
  const LoginResponse({
    this.accessToken = '',
    this.refreshToken = '',
    required this.accessExpiresAt,
    this.requires2fa = false,
    this.twoFactorPendingToken,
    this.staySignedIn = false,
    this.mustChangePassword = false,
    this.requireMfaEnrollment = false,
    this.subscriptionStatus,
    this.gracePhase,
    this.requiresWorkspaceSelection = false,
    this.availableWorkspaces = const <WorkspaceSummary>[],
  });

  /// Empty string when [requires2fa] is true: the backend issues no tokens
  /// until the second factor is verified.
  @JsonKey(defaultValue: '')
  final String accessToken;

  /// Same empty-not-null contract as [accessToken] when [requires2fa].
  @JsonKey(defaultValue: '')
  final String refreshToken;

  @JsonKey(name: 'expiresAt')
  final DateTime accessExpiresAt;

  @JsonKey(name: 'requires2FA', defaultValue: false)
  final bool requires2fa;

  /// Single-use, account-bound second-factor ticket issued when
  /// [requires2fa] is `true`. Redeemed at `POST /auth/user/2fa/verify`.
  final String? twoFactorPendingToken;

  @JsonKey(defaultValue: false)
  final bool staySignedIn;

  /// When `true`, the issued JWT carries `mcp=true` and the coach must rotate
  /// their password via `POST /auth/user/force-change-password` before
  /// accessing protected endpoints.
  @JsonKey(defaultValue: false)
  final bool mustChangePassword;

  /// When `true`, tenant/edition policy requires 2FA enrollment before full
  /// API access is granted (`mfa_enroll=true`, enforced after
  /// [mustChangePassword]).
  @JsonKey(defaultValue: false)
  final bool requireMfaEnrollment;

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
