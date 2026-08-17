import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:scripe_coach/core/db/app_database.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';

/// Verifies that a SQLite connection is actually running under an
/// encryption-capable build (SQLite3MultipleCiphers or SQLCipher) with a
/// cipher active, as opposed to the plain, unencrypted sqlite3 build.
///
/// This is an abstraction (rather than a free function baked into
/// [DatabaseOpener]) specifically so [DatabaseOpener.open] can be exercised
/// in unit tests -- via a fake implementation that reports a controlled
/// active/missing status without depending on what the real
/// SQLite3MultipleCiphers build actually does.
///
/// ## Verified, not just documented
///
/// [RealCipherProbe]'s behaviour was confirmed by actually running it
/// against the SQLite3MultipleCiphers build the pubspec.yaml `hooks` entry
/// resolves on this machine, not just by reading docs -- see that class's
/// doc comment for the exact evidence (including a wrong-key-must-fail
/// check, which is the only way to be sure the file is genuinely
/// encrypted and not just tolerating the pragma). It has not yet been
/// re-verified on an actual mobile device / release build, which can use a
/// different resolved binary than this dev machine's `flutter test` run --
/// that remains the recorded limitation.
abstract class CipherProbe {
  /// Returns `true` if [database]'s underlying SQLite connection reports an
  /// active cipher, `false` otherwise. Does not throw -- [DatabaseOpener]
  /// is the one that turns a `false` into a thrown [StorageException].
  Future<bool> assertCipherActive(AppDatabase database);
}

/// Production [CipherProbe]: queries `PRAGMA cipher_salt` on the real
/// connection.
///
/// This is **not** the pragma the task brief originally named
/// (`cipher_version`). That pragma was tried first and empirically does not
/// exist in the SQLite3MultipleCiphers version the pubspec.yaml build hook
/// currently resolves (`PRAGMA cipher_version` and `PRAGMA cipher_provider`
/// both return zero rows unconditionally, keyed or not -- verified by
/// direct experiment, not assumption). `PRAGMA cipher_salt` was chosen
/// after checking SQLite3MultipleCiphers' own docs
/// (https://utelle.github.io/SQLite3MultipleCiphers/docs/configuration/config_sql_pragmas/),
/// which state plainly: "Retrieving the cipher salt is only possible,
/// after PRAGMA key was executed." That is exactly the property this check
/// needs -- confirmed empirically too: zero rows on a fresh connection
/// before any key is set, a real salt value once `PRAGMA key` has run.
///
/// (`PRAGMA cipher` was also considered and rejected: it always returns
/// the configured default cipher name, e.g. `chacha20`, regardless of
/// whether a key was ever applied, so it can't distinguish "codec present"
/// from "codec actually engaged for this connection".)
///
/// The strongest evidence this is a real, working encryption boundary and
/// not just a pragma answering a question honestly: opening the same file
/// a second time with the *wrong* key and attempting a read fails with
/// `file is not a database` -- the classic SQLCipher/SQLite3MultipleCiphers
/// symptom of a file that is genuinely encrypted -- while the *correct* key
/// reopens and reads it back fine (both proven by a regression test in
/// `app_database_test.dart`). Plain, unencrypted sqlite3 does not recognize
/// `cipher_salt` at all and returns zero rows unconditionally, which is
/// exactly what [assertCipherActive] treats as "cipher not active".
class RealCipherProbe implements CipherProbe {
  const RealCipherProbe();

  @override
  Future<bool> assertCipherActive(AppDatabase database) async {
    final rows = await database.customSelect('PRAGMA cipher_salt').get();
    if (rows.isEmpty) return false;

    // Positional access is deliberate here, not a shortcut: verified
    // directly (twice -- once against raw sqlite3, once through drift's
    // own `customSelect`) that this pragma's result column is *not*
    // stably named `cipher_salt` -- SQLite3MultipleCiphers names it
    // dynamically as the salt value itself (e.g. a row shaped like
    // `{0FE00E9C...: 0FE00E9C...}`), so there is no fixed key to look up
    // by. A named lookup (e.g. `rows.first.data['cipher_salt']`) would
    // return `null` unconditionally and silently report the cipher as
    // always inactive.
    final value = rows.first.data.values.first;
    return value != null && value.toString().trim().isNotEmpty;
  }
}

/// The exact shape `TokenVault.obtainDbKey()` produces: 256 bits encoded as
/// 64 lowercase hex characters. [DatabaseOpener.open] rejects anything
/// else before it ever reaches the raw `PRAGMA key` statement.
final RegExp _hexKeyPattern = RegExp(r'^[0-9a-f]{64}$');

/// Opens (and cipher-verifies) SCRIPE Coach's local database.
///
/// Kept separate from [AppDatabase] itself so the schema and the
/// open-time security check are independently testable -- see the doc
/// comment on [AppDatabase].
class DatabaseOpener {
  const DatabaseOpener._();

  /// Opens [file] as an [AppDatabase], applies the encryption key, then
  /// asks [probe] to confirm a cipher is actually active on the resulting
  /// connection before handing the database back to the caller.
  ///
  /// [dbKey] is expected to be the 256-bit, 64-character lowercase-hex key
  /// produced by `TokenVault.obtainDbKey()`. It is applied via SQLCipher's
  /// documented raw-key syntax (`PRAGMA key = "x'<hex>'"`) rather than as a
  /// quoted passphrase: a raw key is used as-is, whereas a passphrase would
  /// additionally be run through PBKDF2 key derivation, which is neither
  /// necessary (the key already has full 256 bits of entropy) nor
  /// reproducible without also persisting matching KDF parameters.
  ///
  /// ## Why the key is applied via `NativeDatabase`'s `setup` callback,
  /// not a `customStatement` after construction
  ///
  /// The first version of this method called `AppDatabase(executor)` and
  /// then ran `PRAGMA key` via `database.customStatement(...)`, on the
  /// theory that running it before anything else on the same object would
  /// make it "first". That is wrong, and running it that way corrupts the
  /// database: **every** query drift runs -- including `customStatement`
  /// -- goes through `doWhenOpened`, which drift uses to lazily run its own
  /// schema migration (the `CREATE TABLE` statements for [AppDatabase]'s
  /// tables) the first time the database is touched, `before` invoking
  /// whatever statement you asked for. So a `customStatement` call for
  /// `PRAGMA key` as the "first" thing done to a freshly-constructed
  /// [AppDatabase] actually runs *after* drift's migration has already
  /// created the schema on the unkeyed connection -- verified directly:
  /// this produced a database whose header ends up keyed but whose
  /// already-written table pages were not, so the very next real read
  /// failed with `file is not a database`.
  ///
  /// `NativeDatabase`'s `setup` parameter exists precisely for this
  /// ("provide encryption keys in SQLCipher implementations", per its own
  /// doc comment): it runs against the raw `sqlite3.Database` immediately
  /// after the file is opened and *before* drift's executor wrapper -- and
  /// therefore before `doWhenOpened`/migrations -- ever sees the
  /// connection. That is the only point at which "run this before
  /// anything else, including our own migrations" is actually true, which
  /// is why [DatabaseOpener] constructs the [NativeDatabase] itself instead
  /// of accepting a pre-built [QueryExecutor] from the caller.
  ///
  /// Throws [StorageException] with code `CIPHER_MISSING` if [probe]
  /// reports the cipher is not active. This is a hard stop, not a degraded
  /// mode: opening this app's local database without encryption at rest is
  /// a security violation, so the (now-unusable) connection is closed
  /// before the exception propagates.
  ///
  /// Note this method does *not* attempt to distinguish "no cipher
  /// available" from "a cipher is available but [dbKey] is wrong for this
  /// file" -- the latter surfaces as whatever raw exception the query that
  /// tripped over it throws (verified: reopening an existing encrypted
  /// file with the wrong key fails with a `SqliteException` reading
  /// `file is not a database`, thrown from inside [probe]'s query, not
  /// this method's own `CIPHER_MISSING` check). Either way, the connection
  /// is always closed before the failure propagates -- see the `catch`
  /// below -- so a failed [open] never leaks an open file handle.
  ///
  /// Throws [ArgumentError] -- before touching the filesystem or SQLite at
  /// all -- if [dbKey] is not exactly 64 lowercase hex characters (the
  /// shape `TokenVault.obtainDbKey()` always produces). [dbKey] is
  /// interpolated directly into the raw `PRAGMA key = "x'<dbKey>'"`
  /// statement below (PRAGMA doesn't support bound parameters), so an
  /// unvalidated value containing a `"` or `'` could break out of the
  /// intended blob-literal and inject arbitrary SQL/PRAGMA text. The only
  /// producer today is trusted, but this is the encryption-key path for a
  /// youth-sports app's local data -- it fails loudly on a malformed key
  /// rather than relying on that always remaining true.
  ///
  /// ## Neither failure path is allowed to carry the key
  ///
  /// Both exceptions thrown from here are shaped so the key value cannot
  /// reach a log line or a crash report. `bootstrap()`'s catch block hands
  /// whatever escapes this method to `AppLogger.error` **and**
  /// `CrashReporter.report`, and the crash reporter is not gated on
  /// `kReleaseMode` -- so an exception whose `toString()` embeds the
  /// database encryption key would ship it off-device the moment a real
  /// reporting vendor is wired into that slot.
  ///
  ///  - the malformed-key [ArgumentError] carries a **message only, never
  ///    the value**: `ArgumentError.value(dbKey, ...)`'s `toString()`
  ///    renders the offending value verbatim, so the length is reported
  ///    instead -- the only part of a malformed key that is diagnostically
  ///    useful anyway;
  ///  - a `PRAGMA key` that is *rejected* surfaces as a bare
  ///    [StorageException] with code `CIPHER_KEY_REJECTED` and no message,
  ///    because `package:sqlite3`'s own `SqliteException.toString()`
  ///    appends `Causing statement: <sql>` -- and the causing statement
  ///    here *is* the key. See [applyKey].
  static Future<AppDatabase> open({
    required String dbKey,
    required CipherProbe probe,
    required File file,
  }) async {
    if (!_hexKeyPattern.hasMatch(dbKey)) {
      // Deliberately not ArgumentError.value: see the doc comment above.
      throw ArgumentError(
        'dbKey must be exactly 64 lowercase hex characters (the shape '
        'TokenVault.obtainDbKey() produces); got ${dbKey.length}',
      );
    }

    final executor = NativeDatabase(
      file,
      setup: (rawDb) => applyKey(rawDb.execute, dbKey),
    );
    final database = AppDatabase(executor);

    final bool cipherActive;
    try {
      cipherActive = await probe.assertCipherActive(database);
    } catch (_) {
      await database.close();
      rethrow;
    }

    if (!cipherActive) {
      await database.close();
      throw const StorageException(code: 'CIPHER_MISSING');
    }

    return database;
  }

  /// Runs the raw `PRAGMA key` statement through [execute], converting any
  /// failure into a bare `StorageException(code: 'CIPHER_KEY_REJECTED')`.
  ///
  /// ## Why the original exception is dropped rather than wrapped
  ///
  /// `package:sqlite3` builds its `SqliteException.toString()` from the
  /// message, the explanation, the operation **and** the SQL that caused
  /// it -- verified against the resolved `sqlite3` 3.5.1 source, whose
  /// `toString()` appends a `Causing statement: <sql>` line whenever
  /// `causingStatement` is set (it is, for anything thrown out of
  /// `execute`). The causing statement on this one line *is* the database
  /// encryption key, spelled out in full inside the blob literal.
  ///
  /// From there it travels: this runs inside `NativeDatabase`'s `setup`
  /// callback, so it escapes through [open], out of
  /// `configureDependencies`, and into `bootstrap()`'s catch block -- which
  /// calls `AppLogger.error(error, stackTrace)` (redacts bearer tokens and
  /// auth JSON fields, and no-ops in release) *and*
  /// `CrashReporter.report(error, stackTrace)`, which is **not** gated on
  /// `kReleaseMode`. `NoopCrashReporter` discards it today; the entire
  /// point of that slot is that a real vendor gets wired in later, at which
  /// moment a wrapped message would upload the key to a third party.
  ///
  /// So nothing from the original is carried across: not `e.toString()`,
  /// not the error object as a `cause`, not a "reason" string. The code
  /// alone is the diagnostic, and it is unambiguous -- there is exactly one
  /// statement in this method. (`AppLogger.redact` also learned to strip
  /// bare 64-char hex strings as defense in depth, but that is a second
  /// line, not the fix: it only covers the debug-console path, never the
  /// crash reporter.)
  ///
  /// Takes the `execute` function rather than the `CommonDatabase` so the
  /// leak-proofing above is directly testable without standing up a real
  /// encrypted connection.
  @visibleForTesting
  static void applyKey(void Function(String sql) execute, String dbKey) {
    try {
      execute('PRAGMA key = "x\'$dbKey\'";');
    } catch (_) {
      throw const StorageException(code: 'CIPHER_KEY_REJECTED');
    }
  }
}
