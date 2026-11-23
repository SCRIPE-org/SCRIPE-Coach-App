// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'SCRIPE Coach';

  @override
  String get loginTitle => 'Sign In';

  @override
  String get loginEmailLabel => 'Email';

  @override
  String get loginUsernameLabel => 'Username or Email';

  @override
  String get loginPasswordLabel => 'Password';

  @override
  String get loginSubmit => 'Sign In';

  @override
  String get errorNetwork => 'Network error. Check your connection.';

  @override
  String get errorTimeout => 'Request timed out. Please try again.';

  @override
  String get errorServer =>
      'Something went wrong on our end. Please try again later.';

  @override
  String get errorValidation => 'Please check your input and try again.';

  @override
  String get errorUnknown => 'Something went wrong. Please try again.';

  @override
  String get errorAuthInvalidCredentials => 'Incorrect username or password.';

  @override
  String get errorAuthAccountLocked =>
      'This account has been locked. Contact your organization\'s administrator.';

  @override
  String get errorAuthAccountDeactivated =>
      'This account has been deactivated. Contact your organization\'s administrator.';

  @override
  String get errorTwoFactorInvalidCode =>
      'That code isn\'t correct. Please try again.';

  @override
  String get errorTwoFactorCodeAlreadyUsed =>
      'That code has already been used. Enter a new code and try again.';

  @override
  String get errorTwoFactorNotEnabled =>
      'Two-factor verification is no longer enabled for this account.';

  @override
  String get errorSessionRevoked =>
      'Your session expired or was revoked. Please sign in again.';

  @override
  String get errorOfflineLeaseExpired =>
      'Offline access window expired. Connect to the internet and sign in again to continue.';

  @override
  String loginQuarantinedNotice(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count unsynced offline items were safely preserved and will sync once you sign in.',
      many:
          '$count unsynced offline items were safely preserved and will sync once you sign in.',
      few:
          '$count unsynced offline items were safely preserved and will sync once you sign in.',
      two:
          '$count unsynced offline items were safely preserved and will sync once you sign in.',
      one: '1 unsynced offline item was safely preserved and will sync once you sign in.',
      zero: '',
    );
    return '$_temp0';
  }

  @override
  String get twoFactorTitle => 'Two-Factor Verification';

  @override
  String get twoFactorCodeLabel => 'Verification Code';

  @override
  String get twoFactorSubmit => 'Verify';

  @override
  String get lockedTitle => 'Locked';

  @override
  String get lockedMessage => 'Your session is locked due to inactivity.';

  @override
  String get lockedReauthButton => 'Sign In Again';

  @override
  String get offlineBanner =>
      'You\'re offline. Some features may be unavailable.';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsTheme => 'Theme';

  @override
  String get logout => 'Log Out';

  @override
  String get homeTitle => 'Home';

  @override
  String get homeSyncStatusStub => 'Sync status: up to date';

  @override
  String get settingsThemeSystem => 'System';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsThemeDark => 'Dark';

  @override
  String get settingsAbout => 'About';

  @override
  String settingsVersion(String version) {
    return 'Version $version';
  }

  @override
  String playersCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count players',
      many: '$count players',
      few: '$count players',
      two: '$count players',
      one: '$count player',
      zero: 'no players',
    );
    return '$_temp0';
  }

  @override
  String get errorPasswordMismatch => 'Passwords do not match.';

  @override
  String get errorPasswordPolicyNotMet =>
      'Password does not meet the security requirements.';

  @override
  String get errorOtpInvalidOrExpired =>
      'Verification code is invalid or expired.';

  @override
  String get errorMustChangePassword =>
      'You must update your password before continuing.';

  @override
  String get errorMfaEnrollmentRequired =>
      'Two-factor authentication setup is required before continuing.';

  @override
  String get onboardingForceChangeTitle => 'Password Update Required';

  @override
  String get onboardingMfaEnrollTitle => 'Two-Factor Setup Required';
}
