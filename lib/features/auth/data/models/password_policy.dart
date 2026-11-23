import 'package:equatable/equatable.dart';
import 'package:json_annotation/json_annotation.dart';

part 'password_policy.g.dart';

/// Mirrors `Identity.Application.Abstractions.PasswordPolicyDto`
/// (`SCRIPE-Backend/src/Modules/Identity/Identity.Application/Abstractions/PasswordPolicyDto.cs`)
/// returned by `GET /api/v1/auth/user/password-policy`.
@JsonSerializable()
class PasswordPolicy extends Equatable {
  const PasswordPolicy({
    this.minLength = 8,
    this.maxLength = 128,
    this.requireUppercase = true,
    this.requireLowercase = false,
    this.requireDigit = true,
    this.requireSpecial = true,
    this.expiryDays,
    this.historyCount = 5,
    this.checkBreachedPasswords = true,
  });

  /// Minimum permitted password length.
  @JsonKey(defaultValue: 8)
  final int minLength;

  /// Maximum permitted password length.
  @JsonKey(defaultValue: 128)
  final int maxLength;

  /// Whether at least one uppercase letter is required.
  @JsonKey(defaultValue: true)
  final bool requireUppercase;

  /// Whether at least one lowercase letter is required.
  @JsonKey(defaultValue: false)
  final bool requireLowercase;

  /// Whether at least one numeric digit is required.
  @JsonKey(defaultValue: true)
  final bool requireDigit;

  /// Whether at least one special character is required.
  @JsonKey(defaultValue: true)
  final bool requireSpecial;

  /// Number of days until password expiry, or `null` when non-expiring.
  final int? expiryDays;

  /// Number of prior passwords blocked from immediate reuse.
  @JsonKey(defaultValue: 5)
  final int historyCount;

  /// Whether breached/common password screening is enforced server-side.
  @JsonKey(defaultValue: true)
  final bool checkBreachedPasswords;

  factory PasswordPolicy.fromJson(Map<String, dynamic> json) =>
      _$PasswordPolicyFromJson(json);

  Map<String, dynamic> toJson() => _$PasswordPolicyToJson(this);

  @override
  List<Object?> get props => [
    minLength,
    maxLength,
    requireUppercase,
    requireLowercase,
    requireDigit,
    requireSpecial,
    expiryDays,
    historyCount,
    checkBreachedPasswords,
  ];
}
