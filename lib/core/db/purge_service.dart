import 'dart:io';

import 'package:scripe_coach/core/auth/token_vault.dart';

/// Wipes this device's local data by crypto-shredding it (NIST SP 800-88,
/// "Purge" class -- Cryptographic Erase), not by merely deleting files.
///
/// ## Why crypto-shred instead of just deleting the database file
///
/// Deleting a file only unlinks its directory entry -- the bytes can remain
/// recoverable on disk (undelete tools, forensic recovery, wear-leveling
/// copies on flash storage) until overwritten, which is not a bound this
/// class can promise. Destroying the encryption key instead
/// (`TokenVault.purgeAll()`, which deletes `db_key` among other things) is
/// what actually renders `coach.db`'s contents permanently unrecoverable --
/// the file's remaining bytes are ciphertext with no key left to decrypt
/// them, anywhere. This is NIST SP 800-88's documented Cryptographic Erase
/// technique for the Purge sanitization class; plain deletion is only the
/// weaker "Clear" class. This matters here specifically because SCRIPE
/// Coach stores youth-sports data -- account deactivation, an expired
/// offline lease, or an explicit remote wipe all need genuine sanitization,
/// not a recoverable delete.
///
/// ## Order of operations is the security property, not an implementation
/// detail
///
/// [purge] destroys the encryption key **first, unconditionally, before
/// anything else that could fail**. File deletion after that point is
/// best-effort cleanup layered *on top of* an already-complete crypto-shred
/// -- it removes ciphertext bytes that are already unreadable, it does not
/// make them unreadable. Concretely: [TokenVault.purgeAll] is awaited
/// before the injected `closeDatabase` callback, and `closeDatabase` before
/// any filesystem deletion, so that if closing the database handle or
/// deleting a file throws, the key is already gone and the data is already
/// cryptographically inaccessible regardless. (Closing the handle before
/// deleting the file is also what avoids fighting an open file lock on
/// platforms that hold one.)
///
/// ## Dependency injection
///
/// Takes its [TokenVault], the directory containing `coach.db` (as a
/// `Future<Directory> Function()`, matching how `path_provider` resolves
/// platform directories asynchronously), and a callback that closes
/// whatever database handle is currently open -- all three as constructor
/// injection, so this class never touches real secure storage or the
/// filesystem in a unit test. The composition root (Task 20) wires the
/// real `path_provider` directory and the live `AppDatabase.close`.
class PurgeService {
  PurgeService({
    required this._vault,
    required this._dbDirectory,
    required this._closeDatabase,
    this._clearOfflineLease,
  });

  final TokenVault _vault;
  final Future<Directory> Function() _dbDirectory;
  final Future<void> Function() _closeDatabase;
  final Future<void> Function()? _clearOfflineLease;

  /// The drift database's on-disk file name. Its `-wal`/`-shm` sidecar
  /// files (SQLite's write-ahead-log convention) share this stem.
  static const String dbFileName = 'coach.db';

  /// Subdirectory (inside the same directory as [dbFileName]) that holds
  /// decrypted attachment cache files -- e.g. media downloaded for local
  /// viewing. No attachment feature exists yet in this skeleton slice, but
  /// the directory this class deletes is fixed now so a later attachment
  /// feature has one place to write into that purge already knows to wipe.
  static const String attachmentCacheDirName = 'attachments';

  /// Crypto-shreds this device's local data, in the order the security
  /// property depends on:
  ///
  /// 1. [TokenVault.purgeAll] -- destroys `db_key` (and every other scoped
  ///    key). This is the step that actually matters: once it completes,
  ///    `coach.db`'s contents are permanently unrecoverable no matter what
  ///    happens next.
  /// 2. `closeDatabase` -- releases the open database handle, if any.
  /// 3. Delete `coach.db`, `coach.db-wal`, `coach.db-shm` (best-effort;
  ///    tolerates any of them not existing).
  /// 4. Delete the attachment cache directory, recursively (best-effort;
  ///    tolerates it not existing).
  ///
  /// Returns the result of [verifyShredded] as a convenience so callers get
  /// immediate confirmation without a second call.
  ///
  /// Steps 2-4 are cleanup on top of an already-irreversible key
  /// destruction, not the mechanism itself -- if any of them throws, the
  /// exception propagates (this method does not swallow it, so a caller
  /// that only checked "did purge() throw?" is not misled into thinking
  /// cleanup fully succeeded), but by that point step 1 has already run to
  /// completion.
  Future<bool> purge() async {
    await _vault.purgeAll();
    if (_clearOfflineLease != null) {
      await _clearOfflineLease();
    }
    await _closeDatabase();

    final dir = await _dbDirectory();
    for (final suffix in const ['', '-wal', '-shm']) {
      final file = File('${dir.path}/$dbFileName$suffix');
      if (await file.exists()) {
        await file.delete();
      }
    }

    final attachmentDir = Directory('${dir.path}/$attachmentCacheDirName');
    if (await attachmentDir.exists()) {
      await attachmentDir.delete(recursive: true);
    }

    return verifyShredded();
  }

  /// Returns `true` only if **both** hold: `coach.db` and its `-wal`/`-shm`
  /// sidecars are all absent from disk, **and** [TokenVault.isEmpty]
  /// reports the vault has no keys left. Either condition alone is not
  /// sufficient -- files being gone with the key still present is not a
  /// crypto-shred (data could be re-derived if a stray copy of the file
  /// exists elsewhere), and the key being gone with a file still present is
  /// an incomplete cleanup worth surfacing, even though the data is already
  /// unrecoverable at that point.
  Future<bool> verifyShredded() async {
    final dir = await _dbDirectory();
    for (final suffix in const ['', '-wal', '-shm']) {
      if (await File('${dir.path}/$dbFileName$suffix').exists()) {
        return false;
      }
    }

    return _vault.isEmpty();
  }
}
