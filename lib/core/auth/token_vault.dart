import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:uuid/uuid.dart';

/// The access/refresh session pair read back from the vault, plus the
/// access token's expiry so callers don't need a second round trip just to
/// decide whether a refresh is due.
class SessionTokens {
  const SessionTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.accessExpiresAt,
  });

  final String accessToken;
  final String refreshToken;
  final DateTime accessExpiresAt;
}

/// The only place tokens and encryption keys touch disk.
///
/// ## Failure doctrine (house rule -- see architecture spec)
///
/// `flutter_secure_storage` is known to fail to *decrypt* on some real
/// devices after the fact (OS upgrades invalidating the Android Keystore,
/// a corrupted iOS Keychain entry, etc.) -- this is not hypothetical, it is
/// documented issue history for the package. This class treats that as a
/// certainty, not an edge case, and applies two different recovery
/// strategies depending on what's at stake if we guess wrong:
///
/// - **Session tokens are cheap to lose.** If we can't read them back, the
///   safe move is to treat the user as logged out: clear whatever is left
///   (best-effort) and return `null`. Re-authenticating is a minor
///   annoyance, never data loss. [readSession] therefore never throws --
///   any [PlatformException] on the read path degrades straight to
///   `null`, per the class's core contract.
/// - **The database key and device id are not cheap to lose.** If
///   [obtainDbKey] can't tell whether a key already exists (because the
///   read itself failed) and blindly generated + wrote a *new* one, it
///   would silently and permanently orphan whatever the drift database was
///   already encrypted with -- an unrecoverable data-loss bug dressed up
///   as "self-healing." So the write-path methods ([saveSession],
///   [clearSession], [obtainDbKey], [obtainDeviceId], [purgeAll]) do the
///   opposite of [readSession]: they never swallow a [PlatformException],
///   they wrap it as a [StorageException] and rethrow so the caller has to
///   deal with it explicitly instead of the failure disappearing.
class TokenVault {
  const TokenVault(this._storage);

  final FlutterSecureStorage _storage;

  static const _keyAccessToken = 'access_token';
  static const _keyRefreshToken = 'refresh_token';
  static const _keyAccessExpiresAt = 'access_expires_at';
  static const _keyDbKey = 'db_key';
  static const _keyDeviceId = 'device_id';
  static const _keyLastSubject = 'last_subject';

  /// Every key this class ever writes. [purgeAll] deletes exactly these.
  static const _allKeys = [
    _keyAccessToken,
    _keyRefreshToken,
    _keyAccessExpiresAt,
    _keyDbKey,
    _keyDeviceId,
    _keyLastSubject,
  ];

  /// The keys that make up a session; deleted together on logout / decrypt
  /// failure. Deliberately excludes [_keyDbKey] and [_keyDeviceId] -- those
  /// outlive a session (device identity and the local DB survive logout).
  static const _sessionKeys = [
    _keyAccessToken,
    _keyRefreshToken,
    _keyAccessExpiresAt,
  ];

  /// Android options: the package's v11 default constructor already routes
  /// through a custom AES-GCM/RSA-OAEP cipher chain unconditionally. The old
  /// `encryptedSharedPreferences` boolean was *removed* in v11 (upstream
  /// deprecated the Jetpack Security backend it configured) -- there is no
  /// flag left to set. `AndroidOptions()` defaults are the encrypted path.
  ///
  /// `resetOnError` is explicitly pinned to `false`, overriding the
  /// package's own default of `true`. Read the native Android
  /// implementation directly (`FlutterSecureStorage.java`'s
  /// `handleStorageError`): with `resetOnError: true`, a single-key decrypt
  /// failure is handled *inside the native layer* -- it deletes the
  /// corrupted key and returns `null` to Dart, without ever throwing a
  /// `PlatformException`. That silently defeats this class's own
  /// `obtainDbKey`/`obtainDeviceId` doctrine ("a read failure must not be
  /// treated as 'no existing value, mint a new one'"): Dart would see a
  /// clean `null` and conclude "first call," silently generating a new key
  /// over one that native code had *just* deleted out from under it --
  /// permanently orphaning the drift database (or churning the device id)
  /// on exactly the Keystore-invalidation-after-OS-upgrade scenario this
  /// class's doc comment names as the reason the doctrine exists.
  /// `resetOnError: false` makes a genuine decrypt failure propagate as a
  /// `PlatformException` all the way to Dart, where `_guarded` converts it
  /// to a `StorageException` instead of it disappearing at the native
  /// layer. (Harmless for `readSession`'s session-token keys either way --
  /// native auto-delete-and-null and this class's own
  /// catch-`PlatformException`-then-clear-and-null produce the same
  /// "logged out" outcome there.)
  static const AndroidOptions androidOptions = AndroidOptions(
    resetOnError: false,
  );

  /// iOS options: `first_unlock_this_device` -- readable as soon as the
  /// device has been unlocked once after boot, and *stays* readable while
  /// the device is locked again afterward (unlike the plain `first_unlock`,
  /// which is also readable, but this variant additionally never migrates
  /// to a new device via backup/restore, which is what we want for a key
  /// that's meaningless off the device it was generated on). This is what
  /// lets a background silent token refresh run while the phone is locked.
  ///
  /// Do not change this value after it ships: switching to a stricter class
  /// later silently breaks locked-device refresh for every install that
  /// already has entries under this one, and switching to a looser class
  /// weakens the posture retroactively. Get it right once, here.
  static const IOSOptions iosOptions = IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  );

  /// Builds a [FlutterSecureStorage] pre-configured with SCRIPE's required
  /// platform options. The composition root (DI setup) should construct the
  /// storage instance it injects into [TokenVault] with this -- [TokenVault]
  /// itself only ever receives the already-built instance via constructor
  /// injection, which is what keeps it trivially testable with a mock.
  static FlutterSecureStorage createStorage() => const FlutterSecureStorage(
    aOptions: androidOptions,
    iOptions: iosOptions,
  );

  /// Persists a new session. Throws [StorageException] if any part of the
  /// write fails -- a partially-written session (e.g. access token saved,
  /// refresh token not) must never look like a successful login to the
  /// caller.
  ///
  /// When [subject] is provided (or extractable from [accessToken]'s JWT
  /// claims), it is saved under `last_subject` and retained across
  /// [clearSession] so quarantined offline mutations remain bound to the
  /// originating coach account across `SESSION_REVOKED` until [purgeAll].
  Future<void> saveSession({
    required String accessToken,
    required String refreshToken,
    required DateTime accessExpiresAt,
    String? subject,
  }) => _guarded(() async {
    await _storage.write(key: _keyAccessToken, value: accessToken);
    await _storage.write(key: _keyRefreshToken, value: refreshToken);
    await _storage.write(
      key: _keyAccessExpiresAt,
      value: accessExpiresAt.toUtc().toIso8601String(),
    );
    final resolvedSubject = subject ?? extractSubjectFromJwt(accessToken);
    if (resolvedSubject != null && resolvedSubject.isNotEmpty) {
      await _storage.write(key: _keyLastSubject, value: resolvedSubject);
    }
  });

  /// Reads the last authenticated subject identifier (kept across
  /// [clearSession] so offline outbox quarantine knows which coach owns
  /// unsynchronized entries; deleted by [purgeAll]). Never throws.
  Future<String?> readLastSubject() async {
    try {
      final value = await _storage.read(key: _keyLastSubject);
      if (value == null || value.isEmpty) return null;
      return value;
    } on PlatformException {
      return null;
    }
  }

  /// Decodes the JSON payload claims of a JWT [token] without verifying its
  /// signature (signature verification is always server-side; client-side
  /// claim inspection is strictly for UI routing / subject correlation).
  /// Returns an empty map if [token] is not a well-formed 3-segment JWT.
  static Map<String, dynamic> decodeJwtClaims(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return const <String, dynamic>{};
    try {
      final normalized = base64Url.normalize(parts[1]);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final parsed = jsonDecode(decoded);
      if (parsed is Map<String, dynamic>) return parsed;
    } catch (_) {
      // Non-JWT or malformed payload degrades to empty claims.
    }
    return const <String, dynamic>{};
  }

  /// Extracts the account subject (`sub`, `nameid`, `NameIdentifier`,
  /// `unique_name`, or `Name`) from a JWT [token], or `null` if unavailable.
  static String? extractSubjectFromJwt(String token) {
    final claims = decodeJwtClaims(token);
    if (claims.isEmpty) return null;
    for (final key in const [
      'sub',
      'nameid',
      'http://schemas.xmlsoap.org/ws/2005/05/identity/claims/nameidentifier',
      'unique_name',
      'http://schemas.xmlsoap.org/ws/2005/05/identity/claims/name',
    ]) {
      final value = claims[key];
      if (value is String && value.isNotEmpty) return value;
    }
    return null;
  }

  /// Reads the current session back. Returns `null` when there isn't one
  /// (fresh install / already logged out) **and** when storage can't be
  /// trusted right now -- those two cases are indistinguishable from the
  /// caller's point of view, and that's intentional: both mean "log the
  /// user out." Never throws.
  Future<SessionTokens?> readSession() async {
    try {
      final accessToken = await _storage.read(key: _keyAccessToken);
      final refreshToken = await _storage.read(key: _keyRefreshToken);
      final expiresRaw = await _storage.read(key: _keyAccessExpiresAt);

      if (accessToken == null || refreshToken == null || expiresRaw == null) {
        // Nothing stored (or a partial write from a prior crash) -- either
        // way there's no usable session.
        return null;
      }

      final accessExpiresAt = DateTime.tryParse(expiresRaw);
      if (accessExpiresAt == null) {
        // Value decrypted fine but isn't a date we recognize -- corrupted
        // rather than absent. Same outcome: not a usable session.
        await _bestEffortClearSession();
        return null;
      }

      return SessionTokens(
        accessToken: accessToken,
        refreshToken: refreshToken,
        accessExpiresAt: accessExpiresAt,
      );
    } on PlatformException {
      // The doctrine case: secure storage failed to decrypt. Clear what we
      // can and report "logged out" -- never let this propagate.
      await _bestEffortClearSession();
      return null;
    }
  }

  /// Explicit logout path. Throws [StorageException] if a delete fails --
  /// silently reporting success while a token is still on disk would be a
  /// security bug (the UI would show "logged out" while the credential
  /// remains readable), so this does not swallow failures the way the
  /// internal decrypt-failure cleanup in [readSession] does.
  Future<void> clearSession() => _guarded(() async {
    for (final key in _sessionKeys) {
      await _storage.delete(key: key);
    }
  });

  /// Best-effort cleanup used only from inside [readSession]'s failure
  /// path, where the enclosing method's contract is "never throw." If
  /// storage is unhealthy enough that even delete fails, there is nothing
  /// more this can safely do -- the caller already gets `null`.
  Future<void> _bestEffortClearSession() async {
    try {
      for (final key in _sessionKeys) {
        await _storage.delete(key: key);
      }
    } on PlatformException {
      // Swallowed deliberately -- see doc comment above.
    }
  }

  /// Returns the local database encryption key, generating a 256-bit
  /// random one on first call. Stable across calls after that.
  ///
  /// Deliberately does **not** catch a read failure and fall through to
  /// "generate a fresh key" -- if a key already exists and we simply
  /// couldn't decrypt it back, overwriting it would permanently orphan the
  /// database it already encrypts. A read failure here is a
  /// [StorageException], not a reason to mint a new key.
  Future<String> obtainDbKey() => _guarded(() async {
    final existing = await _storage.read(key: _keyDbKey);
    if (existing != null) return existing;

    final generated = _generateHexKey(32); // 32 bytes = 256 bits
    await _storage.write(key: _keyDbKey, value: generated);
    return generated;
  });

  /// Returns this install's device id, generating a random uuid v4 on
  /// first call. Stable across calls after that. Same
  /// read-failure-is-not-regeneration reasoning as [obtainDbKey].
  Future<String> obtainDeviceId() => _guarded(() async {
    final existing = await _storage.read(key: _keyDeviceId);
    if (existing != null) return existing;

    final generated = const Uuid().v4();
    await _storage.write(key: _keyDeviceId, value: generated);
    return generated;
  });

  /// Crypto-shred: deletes every key this class ever writes, including
  /// [_keyDbKey] (without it, the local database is unrecoverable, which
  /// is the point) and [_keyDeviceId]. Throws [StorageException] if any
  /// delete fails -- a purge that silently only half-completes must not be
  /// reported as a successful wipe.
  Future<void> purgeAll() => _guarded(() async {
    for (final key in _allKeys) {
      await _storage.delete(key: key);
    }
  });

  /// Returns `true` only if every key this class ever writes -- including
  /// [_keyDbKey] -- is absent from storage. Used by
  /// `PurgeService.verifyShredded()` to confirm a crypto-shred genuinely
  /// took effect, rather than just assuming [purgeAll] having returned
  /// without throwing means it did.
  ///
  /// Deliberately does not reuse [obtainDbKey]/[obtainDeviceId] to check --
  /// those *write* a fresh value when one is missing, which would silently
  /// re-provision the very key a caller is trying to confirm is gone. This
  /// is a pure read: it never writes.
  ///
  /// If storage can't be read at all right now (a [PlatformException]),
  /// this returns `false` rather than propagating -- emptiness can't be
  /// positively confirmed, so it must not be reported as confirmed either.
  Future<bool> isEmpty() async {
    try {
      for (final key in _allKeys) {
        final value = await _storage.read(key: key);
        if (value != null) return false;
      }
      return true;
    } on PlatformException {
      return false;
    }
  }

  /// Runs [action], converting any [PlatformException] into a
  /// [StorageException] instead of swallowing it. Used by every method
  /// except [readSession], which has the opposite (never-throw) contract.
  Future<T> _guarded<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PlatformException catch (e) {
      throw StorageException(code: e.code, debugMessage: e.message);
    }
  }

  static String _generateHexKey(int byteLength) {
    final random = Random.secure();
    final bytes = List<int>.generate(byteLength, (_) => random.nextInt(256));
    final buffer = StringBuffer();
    for (final byte in bytes) {
      buffer.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }
}
