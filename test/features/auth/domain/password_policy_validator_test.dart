import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/features/auth/data/models/password_policy.dart';
import 'package:scripe_coach/features/auth/domain/password_policy_validator.dart';

void main() {
  group('PasswordPolicy.fromJson', () {
    test('parses PasswordPolicyDto fields accurately', () {
      final policy = PasswordPolicy.fromJson(const {
        'minLength': 12,
        'maxLength': 64,
        'requireUppercase': true,
        'requireLowercase': true,
        'requireDigit': true,
        'requireSpecial': false,
        'expiryDays': 90,
        'historyCount': 10,
        'checkBreachedPasswords': false,
      });

      expect(policy.minLength, 12);
      expect(policy.maxLength, 64);
      expect(policy.requireUppercase, isTrue);
      expect(policy.requireLowercase, isTrue);
      expect(policy.requireDigit, isTrue);
      expect(policy.requireSpecial, isFalse);
      expect(policy.expiryDays, 90);
      expect(policy.historyCount, 10);
      expect(policy.checkBreachedPasswords, isFalse);
    });
  });

  group('PasswordPolicyValidator.evaluate', () {
    const strictPolicy = PasswordPolicy(
      minLength: 10,
      maxLength: 32,
      requireUppercase: true,
      requireLowercase: true,
      requireDigit: true,
      requireSpecial: true,
    );

    test('passes when all configured requirements are met', () {
      final result = PasswordPolicyValidator.evaluate(
        'Coach#2026!',
        strictPolicy,
      );

      expect(result.meetsMinLength, isTrue);
      expect(result.meetsMaxLength, isTrue);
      expect(result.meetsUppercase, isTrue);
      expect(result.meetsLowercase, isTrue);
      expect(result.meetsDigit, isTrue);
      expect(result.meetsSpecial, isTrue);
      expect(result.isValid, isTrue);
    });

    test('does not trim leading/trailing spaces during length check', () {
      final result = PasswordPolicyValidator.evaluate(
        '  Coach1! ',
        strictPolicy,
      );

      expect(result.meetsMinLength, isTrue);
      expect(result.meetsSpecial, isTrue);
      expect(result.isValid, isTrue);
    });

    test('flags missing uppercase, lowercase, digit, special, and bounds', () {
      final shortWeak = PasswordPolicyValidator.evaluate('abc', strictPolicy);
      expect(shortWeak.meetsMinLength, isFalse);
      expect(shortWeak.meetsMaxLength, isTrue);
      expect(shortWeak.meetsUppercase, isFalse);
      expect(shortWeak.meetsLowercase, isTrue);
      expect(shortWeak.meetsDigit, isFalse);
      expect(shortWeak.meetsSpecial, isFalse);
      expect(shortWeak.isValid, isFalse);

      final tooLong = PasswordPolicyValidator.evaluate(
        'Coach#2026!Coach#2026!Coach#2026!9',
        strictPolicy,
      );
      expect(tooLong.meetsMaxLength, isFalse);
      expect(tooLong.isValid, isFalse);
    });

    test('marks disabled policy toggles as satisfied automatically', () {
      const relaxed = PasswordPolicy(
        minLength: 6,
        maxLength: 128,
        requireUppercase: false,
        requireLowercase: false,
        requireDigit: false,
        requireSpecial: false,
      );

      final result = PasswordPolicyValidator.evaluate('abcdef', relaxed);
      expect(result.isValid, isTrue);
    });
  });
}
