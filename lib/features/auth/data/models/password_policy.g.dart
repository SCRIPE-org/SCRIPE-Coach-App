// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'password_policy.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

PasswordPolicy _$PasswordPolicyFromJson(Map<String, dynamic> json) =>
    PasswordPolicy(
      minLength: (json['minLength'] as num?)?.toInt() ?? 8,
      maxLength: (json['maxLength'] as num?)?.toInt() ?? 128,
      requireUppercase: json['requireUppercase'] as bool? ?? true,
      requireLowercase: json['requireLowercase'] as bool? ?? false,
      requireDigit: json['requireDigit'] as bool? ?? true,
      requireSpecial: json['requireSpecial'] as bool? ?? true,
      expiryDays: (json['expiryDays'] as num?)?.toInt(),
      historyCount: (json['historyCount'] as num?)?.toInt() ?? 5,
      checkBreachedPasswords: json['checkBreachedPasswords'] as bool? ?? true,
    );

Map<String, dynamic> _$PasswordPolicyToJson(PasswordPolicy instance) =>
    <String, dynamic>{
      'minLength': instance.minLength,
      'maxLength': instance.maxLength,
      'requireUppercase': instance.requireUppercase,
      'requireLowercase': instance.requireLowercase,
      'requireDigit': instance.requireDigit,
      'requireSpecial': instance.requireSpecial,
      'expiryDays': instance.expiryDays,
      'historyCount': instance.historyCount,
      'checkBreachedPasswords': instance.checkBreachedPasswords,
    };
