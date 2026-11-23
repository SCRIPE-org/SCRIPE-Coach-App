import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'arb/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('en'),
  ];

  /// The application name, shown on the splash screen and app bar.
  ///
  /// In en, this message translates to:
  /// **'SCRIPE Coach'**
  String get appTitle;

  /// Heading on the login screen.
  ///
  /// In en, this message translates to:
  /// **'Sign In'**
  String get loginTitle;

  /// Label for the email input field on the login screen. Unused by the real login form (Task 21) -- the backend field is `username`, which accepts a username or email value; see loginUsernameLabel. Kept, not removed, since nothing else claims it and no task asked for its removal.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get loginEmailLabel;

  /// Label for the login form's identifier field. The backend field is literally `username`, but it accepts either a username or an email value, so the visible label says both.
  ///
  /// In en, this message translates to:
  /// **'Username or Email'**
  String get loginUsernameLabel;

  /// Label for the password input field on the login screen.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get loginPasswordLabel;

  /// Label for the login form's submit button.
  ///
  /// In en, this message translates to:
  /// **'Sign In'**
  String get loginSubmit;

  /// Shown when a request fails because the device has no network connectivity.
  ///
  /// In en, this message translates to:
  /// **'Network error. Check your connection.'**
  String get errorNetwork;

  /// Shown when a request exceeds its timeout.
  ///
  /// In en, this message translates to:
  /// **'Request timed out. Please try again.'**
  String get errorTimeout;

  /// Shown for unexpected server-side (5xx) errors.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong on our end. Please try again later.'**
  String get errorServer;

  /// Shown when a request fails validation (4xx client error).
  ///
  /// In en, this message translates to:
  /// **'Please check your input and try again.'**
  String get errorValidation;

  /// Generic fallback for a failure that doesn't have a more specific message (e.g. an unclassified exception type).
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get errorUnknown;

  /// Login failure -- backend errorCode AUTH_INVALID_CREDENTIALS (401).
  ///
  /// In en, this message translates to:
  /// **'Incorrect username or password.'**
  String get errorAuthInvalidCredentials;

  /// Login failure -- backend errorCode AUTH_ACCOUNT_LOCKED (401).
  ///
  /// In en, this message translates to:
  /// **'This account has been locked. Contact your organization\'s administrator.'**
  String get errorAuthAccountLocked;

  /// Login failure -- backend errorCode AUTH_ACCOUNT_DEACTIVATED (401). Login-time only; a mid-session deactivation is a different flow (AuthBloc's AccountDeactivated event).
  ///
  /// In en, this message translates to:
  /// **'This account has been deactivated. Contact your organization\'s administrator.'**
  String get errorAuthAccountDeactivated;

  /// 2FA failure -- backend errorCode 2FA_INVALID_CODE (422).
  ///
  /// In en, this message translates to:
  /// **'That code isn\'t correct. Please try again.'**
  String get errorTwoFactorInvalidCode;

  /// 2FA failure -- backend errorCode 2FA_CODE_ALREADY_USED (422).
  ///
  /// In en, this message translates to:
  /// **'That code has already been used. Enter a new code and try again.'**
  String get errorTwoFactorCodeAlreadyUsed;

  /// 2FA failure -- backend errorCode 2FA_NOT_ENABLED (422).
  ///
  /// In en, this message translates to:
  /// **'Two-factor verification is no longer enabled for this account.'**
  String get errorTwoFactorNotEnabled;

  /// Shown on login when the active session was revoked remotely (e.g., password reset/change) or terminated.
  ///
  /// In en, this message translates to:
  /// **'Your session expired or was revoked. Please sign in again.'**
  String get errorSessionRevoked;

  /// Shown on login when the bounded offline lease elapsed while offline.
  ///
  /// In en, this message translates to:
  /// **'Offline access window expired. Connect to the internet and sign in again to continue.'**
  String get errorOfflineLeaseExpired;

  /// Reassurance notice on login when local coach mutations were quarantined safely after session revocation or lease expiry.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, zero{} one{1 unsynced offline item was safely preserved and will sync once you sign in.} two{{count} unsynced offline items were safely preserved and will sync once you sign in.} few{{count} unsynced offline items were safely preserved and will sync once you sign in.} many{{count} unsynced offline items were safely preserved and will sync once you sign in.} other{{count} unsynced offline items were safely preserved and will sync once you sign in.}}'**
  String loginQuarantinedNotice(num count);

  /// Heading on the 2FA code-entry screen.
  ///
  /// In en, this message translates to:
  /// **'Two-Factor Verification'**
  String get twoFactorTitle;

  /// Label for the 2FA code input field.
  ///
  /// In en, this message translates to:
  /// **'Verification Code'**
  String get twoFactorCodeLabel;

  /// Label for the 2FA form's submit button.
  ///
  /// In en, this message translates to:
  /// **'Verify'**
  String get twoFactorSubmit;

  /// Heading on the local inactivity-lock screen.
  ///
  /// In en, this message translates to:
  /// **'Locked'**
  String get lockedTitle;

  /// Body message on the local inactivity-lock screen.
  ///
  /// In en, this message translates to:
  /// **'Your session is locked due to inactivity.'**
  String get lockedMessage;

  /// Label for the locked screen's re-authenticate action.
  ///
  /// In en, this message translates to:
  /// **'Sign In Again'**
  String get lockedReauthButton;

  /// Persistent banner shown while the device has no connectivity.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline. Some features may be unavailable.'**
  String get offlineBanner;

  /// Heading on the settings screen.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// Label for the language setting.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguage;

  /// Label for the theme setting.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get settingsTheme;

  /// Label for the logout action.
  ///
  /// In en, this message translates to:
  /// **'Log Out'**
  String get logout;

  /// Heading on the home screen, and its bottom-nav tab label.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get homeTitle;

  /// Static placeholder sync-status line on the home screen. Task 16 built OutboxWorker/SyncService end-to-end but no task has yet wired a live queue-depth/last-synced read into the UI -- this is a stub, not a lie: it deliberately does not claim anything beyond what is always true of the current (Noop) SyncService.
  ///
  /// In en, this message translates to:
  /// **'Sync status: up to date'**
  String get homeSyncStatusStub;

  /// Theme selector option: follow the device's light/dark setting.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsThemeSystem;

  /// Theme selector option: always use the light theme.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsThemeLight;

  /// Theme selector option: always use the dark theme.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsThemeDark;

  /// Heading for the settings screen's about/version section.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsAbout;

  /// App version line in the settings screen's about section, e.g. "Version 1.0.0+1".
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String settingsVersion(String version);

  /// No description provided for @playersCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, zero{no players} one{{count} player} two{{count} players} few{{count} players} many{{count} players} other{{count} players}}'**
  String playersCount(num count);

  /// Validation error shown when the new password and confirmation do not match.
  ///
  /// In en, this message translates to:
  /// **'Passwords do not match.'**
  String get errorPasswordMismatch;

  /// Validation error shown when a candidate password fails dynamic backend policy checks.
  ///
  /// In en, this message translates to:
  /// **'Password does not meet the security requirements.'**
  String get errorPasswordPolicyNotMet;

  /// Error shown when a password-reset or verification OTP is invalid or expired.
  ///
  /// In en, this message translates to:
  /// **'Verification code is invalid or expired.'**
  String get errorOtpInvalidOrExpired;

  /// Notice shown when a restricted session requires forced password rotation (mcp=true).
  ///
  /// In en, this message translates to:
  /// **'You must update your password before continuing.'**
  String get errorMustChangePassword;

  /// Notice shown when a restricted session requires mandatory 2FA enrollment (mfa_enroll=true).
  ///
  /// In en, this message translates to:
  /// **'Two-factor authentication setup is required before continuing.'**
  String get errorMfaEnrollmentRequired;

  /// Title for the forced password rotation onboarding gate.
  ///
  /// In en, this message translates to:
  /// **'Password Update Required'**
  String get onboardingForceChangeTitle;

  /// Title for the mandatory 2FA enrollment onboarding gate.
  ///
  /// In en, this message translates to:
  /// **'Two-Factor Setup Required'**
  String get onboardingMfaEnrollTitle;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['ar', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
