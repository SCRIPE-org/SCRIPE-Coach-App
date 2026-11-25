import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';

/// Whether the device is still inside its offline lease window.
enum LeaseStatus {
  /// The lease has not yet reached its stored `max_offline_until` cutoff
  /// (or no cutoff has ever been recorded -- see [OfflineLease.check]).
  active,

  /// The lease's `max_offline_until` cutoff has been reached/passed or
  /// clock-rollback / storage corruption was detected. Bootstrap must force
  /// online re-authentication (quarantining any unsynchronized local edits
  /// safely rather than destroying them, and purging when no unsynced work
  /// remains).
  expired,
}

/// Client-side containment for a device that has gone offline.
///
/// ## Bounded window + clock-rollback defense
///
/// Server-side session revocation (password change, device revoke,
/// deactivation) cannot reach an offline device until connectivity returns.
/// [OfflineLease] limits that exposure strictly:
///
/// 1. **Bounded short horizon:** Defaults to 24 hours (`kDefaultHorizon`,
///    matching non-`staySignedIn` user refresh lifetime) and enforces a hard
///    [maxHorizon] cap on [renew] so neither stale client defaults nor
///    oversized cutoffs grant multi-day unverified offline access.
/// 2. **Monotonic high-water clock check:** Persists `last_seen_utc` so
///    rolling the device wall-clock backward past [clockRollbackTolerance]
///    immediately reports [LeaseStatus.expired] instead of extending offline
///    access.
/// 3. **Fail-closed doctrine:** Storage read errors, unparseable timestamps,
///    or inconsistent state (`last_seen_utc` without `max_offline_until`) all
///    report [LeaseStatus.expired].
class OfflineLease {
  OfflineLease(
    this._storage, {
    Duration defaultHorizon = kDefaultHorizon,
    this._maxHorizon = kDefaultMaxHorizon,
    this._clockRollbackTolerance = kDefaultClockRollbackTolerance,
  }) : _defaultHorizon = defaultHorizon <= _maxHorizon
           ? defaultHorizon
           : _maxHorizon;

  /// Strictly bounded 24-hour default offline grace window.
  static const Duration kDefaultHorizon = Duration(hours: 24);

  /// Hard upper bound applied to any lease renewal.
  static const Duration kDefaultMaxHorizon = Duration(hours: 24);

  /// Small tolerance for minor NTP clock adjustments without allowing
  /// meaningful wall-clock rollback bypasses.
  static const Duration kDefaultClockRollbackTolerance = Duration(minutes: 5);

  final FlutterSecureStorage _storage;
  final Duration _defaultHorizon;
  final Duration _maxHorizon;
  final Duration _clockRollbackTolerance;

  static const _keyMaxOfflineUntil = 'offline_lease_max_offline_until';
  static const _keyLastSeenUtc = 'offline_lease_last_seen_utc';

  /// The bounded default horizon used by [renewWithDefaultHorizon].
  Duration get defaultHorizon => _defaultHorizon;

  /// Maximum offline lease horizon enforced on every [renew].
  Duration get maxHorizon => _maxHorizon;

  /// Stores [maxOfflineUntil] (clamped to `now + maxHorizon`) and updates the
  /// monotonic `last_seen_utc` watermark.
  ///
  /// Throws [StorageException] if persisting either key fails.
  Future<void> renew(DateTime maxOfflineUntil, {DateTime? now}) =>
      _guarded(() async {
        final baselineNow = (now ?? DateTime.now()).toUtc();
        final ceiling = baselineNow.add(_maxHorizon);
        final targetUtc = maxOfflineUntil.toUtc();
        final boundedCutoff = targetUtc.isAfter(ceiling) ? ceiling : targetUtc;

        await _storage.write(
          key: _keyMaxOfflineUntil,
          value: boundedCutoff.toIso8601String(),
        );
        await _storage.write(
          key: _keyLastSeenUtc,
          value: baselineNow.toIso8601String(),
        );
      });

  /// Renews using `now + `[defaultHorizon] (bounded by [maxHorizon]).
  Future<void> renewWithDefaultHorizon(DateTime now) =>
      renew(now.toUtc().add(_defaultHorizon), now: now);

  /// Clears stored lease cutoffs and clock watermarks (used during purge).
  Future<void> clear() => _guarded(() async {
    await _storage.delete(key: _keyMaxOfflineUntil);
    await _storage.delete(key: _keyLastSeenUtc);
  });

  /// Reports whether [now] is still inside the bounded lease window without
  /// clock rollback or storage failure.
  Future<LeaseStatus> check(DateTime now) async {
    final nowUtc = now.toUtc();
    String? rawCutoff;
    String? rawLastSeen;
    try {
      rawCutoff = await _storage.read(key: _keyMaxOfflineUntil);
      rawLastSeen = await _storage.read(key: _keyLastSeenUtc);
    } on PlatformException {
      return LeaseStatus.expired;
    }

    if (rawCutoff == null) {
      // Inconsistent state (a watermark exists without a lease cutoff) fails
      // closed; a genuinely unstarted fresh install reports active.
      return rawLastSeen == null ? LeaseStatus.active : LeaseStatus.expired;
    }

    final maxOfflineUntil = DateTime.tryParse(rawCutoff)?.toUtc();
    if (maxOfflineUntil == null) {
      return LeaseStatus.expired;
    }

    DateTime? lastSeenUtc;
    if (rawLastSeen != null) {
      lastSeenUtc = DateTime.tryParse(rawLastSeen)?.toUtc();
      if (lastSeenUtc == null) {
        return LeaseStatus.expired;
      }
      final earliestAcceptable = lastSeenUtc.subtract(_clockRollbackTolerance);
      if (nowUtc.isBefore(earliestAcceptable)) {
        return LeaseStatus.expired;
      }
    }

    if (!nowUtc.isBefore(maxOfflineUntil)) {
      return LeaseStatus.expired;
    }

    // Advance monotonic watermark forward when time progresses. Best-effort:
    // if storage rejects the update, fail closed on next check or let expiry
    // bound hold.
    if (lastSeenUtc == null || nowUtc.isAfter(lastSeenUtc)) {
      try {
        await _storage.write(
          key: _keyLastSeenUtc,
          value: nowUtc.toIso8601String(),
        );
      } on PlatformException {
        return LeaseStatus.expired;
      }
    }

    return LeaseStatus.active;
  }

  Future<T> _guarded<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PlatformException catch (e) {
      throw StorageException(code: e.code, debugMessage: e.message);
    }
  }
}
