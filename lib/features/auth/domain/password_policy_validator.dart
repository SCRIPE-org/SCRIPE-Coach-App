import 'package:equatable/equatable.dart';
import 'package:scripe_coach/features/auth/data/models/password_policy.dart';

/// Result of evaluating a candidate password against a [PasswordPolicy].
class PasswordPolicyEvaluation extends Equatable {
  const PasswordPolicyEvaluation({
    required this.meetsMinLength,
    required this.meetsMaxLength,
    required this.meetsUppercase,
    required this.meetsLowercase,
    required this.meetsDigit,
    required this.meetsSpecial,
    required this.isValid,
  });

  final bool meetsMinLength;
  final bool meetsMaxLength;
  final bool meetsUppercase;
  final bool meetsLowercase;
  final bool meetsDigit;
  final bool meetsSpecial;
  final bool isValid;

  @override
  List<Object?> get props => [
    meetsMinLength,
    meetsMaxLength,
    meetsUppercase,
    meetsLowercase,
    meetsDigit,
    meetsSpecial,
    isValid,
  ];
}

/// Evaluates candidate passwords against backend [PasswordPolicy] rules.
///
/// Mirrors `TenantPasswordValidator` on the backend: passwords are NEVER
/// trimmed (spaces are valid characters), and special-character detection treats
/// any non-letter, non-digit character as special (`!char.IsLetterOrDigit`).
abstract final class PasswordPolicyValidator {
  static final RegExp _uppercase = RegExp(r'\p{Lu}', unicode: true);
  static final RegExp _lowercase = RegExp(r'\p{Ll}', unicode: true);
  static final RegExp _digit = RegExp(r'\p{Nd}', unicode: true);
  static final RegExp _special = RegExp(r'[^\p{L}\p{N}]', unicode: true);

  /// Evaluates [password] against every active rule in [policy].
  static PasswordPolicyEvaluation evaluate(
    String password,
    PasswordPolicy policy,
  ) {
    final meetsMinLength = password.length >= policy.minLength;
    final effectiveMaxLength = policy.maxLength > 0 ? policy.maxLength : 128;
    final meetsMaxLength = password.length <= effectiveMaxLength;
    final meetsUppercase =
        !policy.requireUppercase || _uppercase.hasMatch(password);
    final meetsLowercase =
        !policy.requireLowercase || _lowercase.hasMatch(password);
    final meetsDigit = !policy.requireDigit || _digit.hasMatch(password);
    final meetsSpecial = !policy.requireSpecial || _special.hasMatch(password);

    final isValid =
        meetsMinLength &&
        meetsMaxLength &&
        meetsUppercase &&
        meetsLowercase &&
        meetsDigit &&
        meetsSpecial;

    return PasswordPolicyEvaluation(
      meetsMinLength: meetsMinLength,
      meetsMaxLength: meetsMaxLength,
      meetsUppercase: meetsUppercase,
      meetsLowercase: meetsLowercase,
      meetsDigit: meetsDigit,
      meetsSpecial: meetsSpecial,
      isValid: isValid,
    );
  }
}
