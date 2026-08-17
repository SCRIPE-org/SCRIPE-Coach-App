import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';

/// Whether the device is still inside its offline lease window.
enum LeaseStatus {
  /// The lease has not yet reached its stored `max_offline_until` cutoff
  /// (or no cutoff has ever been recorded -- see [OfflineLease.check]).
  active,

  /// The lease's `max_offline_until` cutoff has been reached or passed.
  /// Bootstrap must treat this as: refuse reads, crypto-shred (design
  /// spec 9.4), re-bootstrap from the server (wired in Task 21).
  expired,
}

/// Client-side containment for a device that has gone offline.
///
/// ## Why this exists
///
/// Server-side session revocation (deactivation, explicit remote wipe,
/// device revoke) cannot reach a device that has no connectivity -- there
/// is no network path for the backend to tell an offline phone "your
/// access is gone." [OfflineLease] is the actual security boundary for
/// that gap: every successful sync stamps a signed `max_offline_until`
/// cutoff (design spec 8, "Offline core"); once local wall-clock time
/// passes that cutoff without a fresh sync to renew it, the device must
/// stop trusting its local, encrypted copy of the data and fall back to
/// crypto-shredding it (design spec 9.4) rather than assume "no news is
/// good news."
///
/// `maxOfflineUntil` is meant to arrive from the server, signed, so a
/// compromised or tampered client cannot simply extend its own offline
/// window -- this class only stores and compares the value; it does not
/// mint or verify a signature itself (that lives with whatever calls
/// [renew] once the real sync/lease-issuing endpoint exists).
///
/// ## Storage
///
/// "TokenVault-adjacent": backed by the same kind of [FlutterSecureStorage]
/// instance as `TokenVault`, under its own key -- deliberately a separate,
/// narrower class rather than a new method bolted onto `TokenVault`, since
/// the lease's read/fail-closed semantics below are different from
/// `TokenVault.readSession`'s "never throw, just report logged out"
/// contract.
///
/// ## Fail-closed doctrine
///
/// Unlike `TokenVault.readSession` (which treats "can't verify" as "log
/// out," a cheap, fully-recoverable outcome), [check] treats "can't
/// verify the lease is still valid" -- an unreadable store, or a stored
/// value that fails to parse -- as [LeaseStatus.expired], not
/// [LeaseStatus.active]. The alternative (defaulting to "active" whenever
/// something is wrong) would silently defeat the entire containment this
/// class exists to provide: a corrupted or unreadable lease record must
/// never be interpreted as "unlimited offline access." The one exception
/// is a lease that has genuinely never been established yet (nothing
/// stored, not a read failure) -- see [check]'s doc comment for why that
/// specific case reports [LeaseStatus.active] instead.
class OfflineLease {
  // Initializing formal with a private field name for `defaultHorizon` --
  // same pattern as `OutboxWorker`'s constructor (see that class's doc
  // comment): Dart exposes this as the underscore-stripped named
  // parameter `defaultHorizon`, which is what lets callers (including
  // every test in offline_lease_test.dart) construct this with
  // `defaultHorizon: ...` without this class needing to expose the field
  // itself.
  OfflineLease(this._storage, {this._defaultHorizon = const Duration(days: 7)});

  final FlutterSecureStorage _storage;
  final Duration _defaultHorizon;

  static const _keyMaxOfflineUntil = 'offline_lease_max_offline_until';

  /// The horizon used by [renewWithDefaultHorizon] when no server-signed
  /// value is available yet. Product-tunable; defaults to 7 days per
  /// design spec 8.
  Duration get defaultHorizon => _defaultHorizon;

  /// Stores [maxOfflineUntil] verbatim as the new lease cutoff. Intended
  /// to be called with the server-signed value on every successful sync
  /// (design spec 8) -- this class does not compute the value itself when
  /// one is available.
  ///
  /// Throws [StorageException] if the write fails -- a renewal that
  /// silently fails to persist would leave the device relying on a stale
  /// (or absent) cutoff without knowing it, the opposite of what renewal
  /// is for.
  Future<void> renew(DateTime maxOfflineUntil) => _guarded(
    () => _storage.write(
      key: _keyMaxOfflineUntil,
      value: maxOfflineUntil.toUtc().toIso8601String(),
    ),
  );

  /// Convenience for renewing when no server-signed cutoff is available
  /// yet (e.g. this skeleton phase, before the real lease-issuing sync
  /// endpoint exists): renews using `now + `[defaultHorizon].
  Future<void> renewWithDefaultHorizon(DateTime now) =>
      renew(now.add(_defaultHorizon));

  /// Reports whether [now] is still inside the lease window.
  ///
  /// Three outcomes:
  /// - No cutoff has ever been stored (fresh install, or a device that
  ///   authenticated but hasn't completed [renew] yet) -->
  ///   [LeaseStatus.active]. This is the one case where "nothing on
  ///   record" does not fail closed: a lease that was never started has
  ///   nothing to have expired, and the moment this device successfully
  ///   talks to the server (which is how it got here) [renew] establishes
  ///   a real baseline. Treating this as expired would make a legitimate
  ///   fresh bootstrap immediately trigger a destructive, irreversible
  ///   crypto-shred (design spec 9.4) for no policy violation at all.
  /// - A cutoff is stored but [now] has reached or passed it -->
  ///   [LeaseStatus.expired]. The comparison is inclusive at the boundary
  ///   deliberately -- `now == maxOfflineUntil` counts as expired, not
  ///   one tick of grace past it.
  /// - Storage can't be read, or the stored value can't be parsed -->
  ///   [LeaseStatus.expired] (fail closed -- see class doc comment).
  Future<LeaseStatus> check(DateTime now) async {
    String? raw;
    try {
      raw = await _storage.read(key: _keyMaxOfflineUntil);
    } on PlatformException {
      return LeaseStatus.expired;
    }

    if (raw == null) {
      return LeaseStatus.active;
    }

    final maxOfflineUntil = DateTime.tryParse(raw);
    if (maxOfflineUntil == null) {
      return LeaseStatus.expired;
    }

    return now.isBefore(maxOfflineUntil)
        ? LeaseStatus.active
        : LeaseStatus.expired;
  }

  Future<T> _guarded<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PlatformException catch (e) {
      throw StorageException(code: e.code, debugMessage: e.message);
    }
  }
}
