// REDESIGN-PENDING
//
// Shared code -> localized-message lookup for the login and 2FA screens.
// Real login/2FA failures arrive as a 401/422 with a specific backend
// `errorCode` (design spec §7.2) -- this is NOT field-level validation error
// rendering (a `ValidationException.fieldErrors` map); it is a single,
// whole-form message keyed off `AppException.code`.

import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';

/// Maps a typed [AppException] from a login or 2FA attempt to a localized,
/// user-facing message -- never the raw backend string.
///
/// `error.code` is checked first, against every code either flow can
/// actually produce (design spec §7.2, `AuthApi`'s doc comments):
/// `AUTH_INVALID_CREDENTIALS` / `AUTH_ACCOUNT_LOCKED` /
/// `AUTH_ACCOUNT_DEACTIVATED` from login, `2FA_INVALID_CODE` /
/// `2FA_CODE_ALREADY_USED` / `2FA_NOT_ENABLED` from 2FA verification.
///
/// Anything else (no code, or a code neither flow documents -- a network
/// blip, a timeout, an unclassified 5xx) falls back to the already-existing
/// generic strings, keyed by exception *type* rather than code, since those
/// failure modes don't carry a stable app-specific code to switch on.
String authErrorMessage(AppLocalizations l10n, AppException error) {
  return switch (error.code) {
    'AUTH_INVALID_CREDENTIALS' => l10n.errorAuthInvalidCredentials,
    'AUTH_ACCOUNT_LOCKED' => l10n.errorAuthAccountLocked,
    'AUTH_ACCOUNT_DEACTIVATED' => l10n.errorAuthAccountDeactivated,
    '2FA_INVALID_CODE' => l10n.errorTwoFactorInvalidCode,
    '2FA_CODE_ALREADY_USED' => l10n.errorTwoFactorCodeAlreadyUsed,
    '2FA_NOT_ENABLED' => l10n.errorTwoFactorNotEnabled,
    'SESSION_REVOKED' => l10n.errorSessionRevoked,
    'OFFLINE_LEASE_EXPIRED' => l10n.errorOfflineLeaseExpired,
    'PASSWORD_MISMATCH' => l10n.errorPasswordMismatch,
    'PASSWORD_POLICY_NOT_MET' => l10n.errorPasswordPolicyNotMet,
    'OTP_INVALID_OR_EXPIRED' => l10n.errorOtpInvalidOrExpired,
    'MUST_CHANGE_PASSWORD' => l10n.errorMustChangePassword,
    'MFA_ENROLLMENT_REQUIRED' => l10n.errorMfaEnrollmentRequired,
    _ => _fallbackMessage(l10n, error),
  };
}

/// Exhaustive over every [AppException] subtype (no `default` arm), so a
/// future 10th subtype is a compile error here until this is updated too --
/// same discipline as `authRedirect`'s exhaustive switch over [AuthState].
String _fallbackMessage(AppLocalizations l10n, AppException error) {
  return switch (error) {
    NetworkException() => l10n.errorNetwork,
    TimeoutException() => l10n.errorTimeout,
    ServerException() => l10n.errorServer,
    ValidationException() => l10n.errorValidation,
    UnauthorizedException() => l10n.errorUnknown,
    ForbiddenException() => l10n.errorUnknown,
    ConflictException() => l10n.errorUnknown,
    StorageException() => l10n.errorUnknown,
    UnknownException() => l10n.errorUnknown,
  };
}
