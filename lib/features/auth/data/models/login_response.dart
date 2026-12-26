import 'package:json_annotation/json_annotation.dart';

part 'login_response.g.dart';

/// Shared TokenResponse returned by CustomerAccountAuthController on login,
/// second-factor verification and refresh. An outstanding second factor
/// produces empty tokens. Locked or disabled accounts return HTTP errors.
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
  /// subscription is in its past-due grace period (operational user flows only,
  /// today).
  final String? gracePhase;

  /// Always `false` for a coach response -- see class doc. When `true`
  /// (operational user multi-tenant login only, today) no tokens are issued and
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
/// backend's operational-user multi-tenant vocabulary (`tenantId`/`tenantName`) to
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
