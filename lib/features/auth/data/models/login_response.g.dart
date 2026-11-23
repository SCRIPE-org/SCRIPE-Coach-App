// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'login_response.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

LoginResponse _$LoginResponseFromJson(Map<String, dynamic> json) =>
    LoginResponse(
      accessToken: json['accessToken'] as String? ?? '',
      refreshToken: json['refreshToken'] as String? ?? '',
      accessExpiresAt: DateTime.parse(json['expiresAt'] as String),
      requires2fa: json['requires2FA'] as bool? ?? false,
      twoFactorPendingToken: json['twoFactorPendingToken'] as String?,
      staySignedIn: json['staySignedIn'] as bool? ?? false,
      mustChangePassword: json['mustChangePassword'] as bool? ?? false,
      requireMfaEnrollment: json['requireMfaEnrollment'] as bool? ?? false,
      subscriptionStatus: json['subscriptionStatus'] as String?,
      gracePhase: json['gracePhase'] as String?,
      requiresWorkspaceSelection:
          json['requiresWorkspaceSelection'] as bool? ?? false,
      availableWorkspaces:
          (json['availableWorkspaces'] as List<dynamic>?)
              ?.map((e) => WorkspaceSummary.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const <WorkspaceSummary>[],
    );

Map<String, dynamic> _$LoginResponseToJson(LoginResponse instance) =>
    <String, dynamic>{
      'accessToken': instance.accessToken,
      'refreshToken': instance.refreshToken,
      'expiresAt': instance.accessExpiresAt.toIso8601String(),
      'requires2FA': instance.requires2fa,
      'twoFactorPendingToken': instance.twoFactorPendingToken,
      'staySignedIn': instance.staySignedIn,
      'mustChangePassword': instance.mustChangePassword,
      'requireMfaEnrollment': instance.requireMfaEnrollment,
      'subscriptionStatus': instance.subscriptionStatus,
      'gracePhase': instance.gracePhase,
      'requiresWorkspaceSelection': instance.requiresWorkspaceSelection,
      'availableWorkspaces': instance.availableWorkspaces,
    };

WorkspaceSummary _$WorkspaceSummaryFromJson(Map<String, dynamic> json) =>
    WorkspaceSummary(
      id: json['tenantId'] as String,
      name: json['tenantName'] as String,
      isLocked: json['isLocked'] as bool? ?? false,
      isDisabled: json['isDisabled'] as bool? ?? false,
    );

Map<String, dynamic> _$WorkspaceSummaryToJson(WorkspaceSummary instance) =>
    <String, dynamic>{
      'tenantId': instance.id,
      'tenantName': instance.name,
      'isLocked': instance.isLocked,
      'isDisabled': instance.isDisabled,
    };
