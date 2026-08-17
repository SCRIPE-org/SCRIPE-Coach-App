import 'dart:io';

// `DatabaseOpener` and `isNull` are hidden: drift's own public API exports
// a same-named `DatabaseOpener` typedef (the `LazyDatabase` opener
// callback, unrelated to this project's `DatabaseOpener` class) and a
// same-named `isNull` top-level helper (for column expressions), both of
// which would otherwise collide with, respectively,
// `scripe_coach`'s `DatabaseOpener` and `package:matcher`'s `isNull`
// matcher used below.
import 'package:drift/drift.dart' hide DatabaseOpener, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/db/app_database.dart';
import 'package:scripe_coach/core/db/database_opener.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';

// `SqliteException` (used below to reproduce exactly what package:sqlite3
// throws out of `execute`) needs no import of its own -- `drift/native.dart`
// already re-exports it.

/// A 256-bit key in the same shape `TokenVault.obtainDbKey()` produces
/// (64 lowercase hex characters) -- used so `DatabaseOpener.open`'s
/// `PRAGMA key = "x'...'"` statement is syntactically the real thing, not
/// a stand-in string.
///
/// Built programmatically rather than as a hand-typed 64-character
/// literal: an earlier version of this file hand-typed both this constant
/// and the "wrong key" regression test's key, and BOTH were silently 62
/// characters, not 64 -- an easy mistake to make and not notice by eye,
/// caught only once `DatabaseOpener.open` grew real format validation.
/// Building it from a repeating pattern makes its length obviously correct
/// by construction instead of by counting.
final _testDbKey = List.generate(64, (i) => '0123456789abcdef'[i % 16]).join();

/// A different, also well-formed 64-hex-char key -- used by the "wrong
/// key" regression test below. Same rationale as [_testDbKey] for why
/// this is built rather than hand-typed.
final _wrongDbKey = ''.padLeft(64, 'f');

/// Test-only [CipherProbe] that reports whatever [active] says, without
/// running any query against the database at all.
///
/// This is what lets both branches of [DatabaseOpener.open] be exercised
/// deterministically -- including the `false` branch, which can't be
/// produced honestly against the real SQLite3MultipleCiphers build these
/// tests otherwise run against (see the `RealCipherProbe reports the
/// cipher genuinely active...` test further down, and [RealCipherProbe]'s
/// own doc comment for how that was verified).
class FakeCipherProbe implements CipherProbe {
  FakeCipherProbe({required this.active});

  final bool active;

  /// Every database this probe was asked to check, in call order -- lets
  /// tests assert the probe was actually consulted (and with what).
  final List<AppDatabase> checkedDatabases = [];

  @override
  Future<bool> assertCipherActive(AppDatabase database) async {
    checkedDatabases.add(database);
    return active;
  }
}

void main() {
  // Guards _testDbKey itself against silently drifting off the 64-char
  // shape DatabaseOpener.open now requires -- an earlier version of this
  // constant was 62 characters (miscounted by hand) and nothing caught it
  // until DatabaseOpener.open grew real format validation.
  assert(RegExp(r'^[0-9a-f]{64}$').hasMatch(_testDbKey));

  group('OutboxEntries', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('insert/readback is ordered by clientSequence', () async {
      // Inserted out of clientSequence order on purpose, so the assertion
      // below actually exercises ORDER BY rather than incidentally passing
      // because insertion order matched.
      await db
          .into(db.outboxEntries)
          .insert(
            OutboxEntriesCompanion.insert(
              id: 'op-3',
              entity: 'booking',
              payload: '{"n":3}',
              clientSequence: 3,
              createdAt: DateTime.utc(2026, 1, 3),
            ),
          );
      await db
          .into(db.outboxEntries)
          .insert(
            OutboxEntriesCompanion.insert(
              id: 'op-1',
              entity: 'booking',
              payload: '{"n":1}',
              clientSequence: 1,
              createdAt: DateTime.utc(2026, 1, 1),
            ),
          );
      await db
          .into(db.outboxEntries)
          .insert(
            OutboxEntriesCompanion.insert(
              id: 'op-2',
              entity: 'booking',
              payload: '{"n":2}',
              clientSequence: 2,
              createdAt: DateTime.utc(2026, 1, 2),
            ),
          );

      final ordered = await (db.select(
        db.outboxEntries,
      )..orderBy([(t) => OrderingTerm(expression: t.clientSequence)])).get();

      expect(ordered.map((r) => r.id).toList(), ['op-1', 'op-2', 'op-3']);
      expect(ordered.map((r) => r.clientSequence).toList(), [1, 2, 3]);

      // Guard against the test accidentally passing because the table
      // happens to already be in insertion order for other reasons: read
      // back unordered too, and confirm it does NOT match ascending order
      // (it matches insertion order: 3, 1, 2).
      final unordered = await db.select(db.outboxEntries).get();
      expect(unordered.map((r) => r.clientSequence).toList(), [3, 1, 2]);
    });

    test('attemptCount and status default correctly on insert', () async {
      await db
          .into(db.outboxEntries)
          .insert(
            OutboxEntriesCompanion.insert(
              id: 'op-1',
              entity: 'booking',
              payload: '{}',
              clientSequence: 1,
              createdAt: DateTime.utc(2026, 1, 1),
            ),
          );

      final row = await db.select(db.outboxEntries).getSingle();
      expect(row.attemptCount, 0);
      expect(row.status, 'pending');
    });

    test('clientSequence uniqueness is enforced by the database', () async {
      await db
          .into(db.outboxEntries)
          .insert(
            OutboxEntriesCompanion.insert(
              id: 'op-1',
              entity: 'booking',
              payload: '{}',
              clientSequence: 1,
              createdAt: DateTime.utc(2026, 1, 1),
            ),
          );

      await expectLater(
        db
            .into(db.outboxEntries)
            .insert(
              OutboxEntriesCompanion.insert(
                id: 'op-2',
                entity: 'booking',
                payload: '{}',
                clientSequence: 1, // duplicate -- must be rejected
                createdAt: DateTime.utc(2026, 1, 1),
              ),
            ),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('SyncStates', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('insert/readback with nullable cursor', () async {
      await db
          .into(db.syncStates)
          .insert(
            SyncStatesCompanion.insert(
              entity: 'booking',
              updatedAt: DateTime.utc(2026, 1, 1),
            ),
          );

      final row = await db.select(db.syncStates).getSingle();
      expect(row.entity, 'booking');
      expect(row.cursor, isNull);
    });

    test('entity is the primary key -- duplicate entity is rejected', () async {
      await db
          .into(db.syncStates)
          .insert(
            SyncStatesCompanion.insert(
              entity: 'booking',
              updatedAt: DateTime.utc(2026, 1, 1),
            ),
          );

      await expectLater(
        db
            .into(db.syncStates)
            .insert(
              SyncStatesCompanion.insert(
                entity: 'booking',
                updatedAt: DateTime.utc(2026, 1, 2),
              ),
            ),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('DatabaseOpener.open', () {
    // A real (non in-memory) file per test: SQLite3MultipleCiphers refuses
    // to key an in-memory/temporary database at all ("Setting key not
    // supported for in-memory or temporary databases") once the pubspec.yaml
    // build hook actually resolves the cipher-capable binary, so exercising
    // PRAGMA key for real -- which is the whole point of these tests --
    // needs an on-disk file, same as production.
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('scripe_coach_db_test');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    group('rejects a malformed dbKey before it ever reaches the raw SQL '
        'statement', () {
      // dbKey is interpolated directly into `PRAGMA key = "x'$dbKey'"`
      // (PRAGMA has no bound-parameter support), so an unvalidated value
      // containing a quote character could break out of the intended
      // blob literal. Each case here must be rejected before
      // DatabaseOpener.open ever touches the filesystem or SQLite --
      // proven by the probe never being consulted.
      final invalidKeys = <String, String>{
        'too short (63 chars)': _testDbKey.substring(0, 63),
        'too long (65 chars)': '${_testDbKey}0',
        'uppercase hex': _testDbKey.toUpperCase(),
        'contains a double quote': '${_testDbKey.substring(0, 63)}"',
        "contains a single quote": '${_testDbKey.substring(0, 63)}\'',
        'non-hex characters': 'z' * 64,
      };

      for (final entry in invalidKeys.entries) {
        test(entry.key, () async {
          final probe = FakeCipherProbe(active: true);

          await expectLater(
            DatabaseOpener.open(
              dbKey: entry.value,
              probe: probe,
              file: File('${tempDir.path}/malformed_key.db'),
            ),
            throwsA(
              isA<ArgumentError>()
                  .having(
                    (e) => e.message.toString(),
                    'message',
                    contains('dbKey'),
                  )
                  // The security half of this assertion, and the reason
                  // this is a plain `ArgumentError` rather than
                  // `ArgumentError.value`: the latter's `toString()`
                  // renders the offending value, and `bootstrap()`'s catch
                  // block feeds whatever escapes here to both `AppLogger`
                  // and `CrashReporter` (the reporter is not gated on
                  // `kReleaseMode`). A malformed key is still a key.
                  .having(
                    (e) => e.toString(),
                    'toString()',
                    isNot(contains(entry.value)),
                  )
                  .having(
                    (e) => e.toString(),
                    'toString()',
                    contains('${entry.value.length}'),
                  ),
            ),
          );

          expect(probe.checkedDatabases, isEmpty);
        });
      }
    });

    test(
      'sequences PRAGMA key before the cipher check, then returns the '
      'opened database when the probe reports the cipher is active',
      () async {
        final probe = FakeCipherProbe(active: true);

        final db = await DatabaseOpener.open(
          dbKey: _testDbKey,
          probe: probe,
          file: File('${tempDir.path}/fake_active.db'),
        );

        // The probe having been consulted at all (post-key) is the important
        // assertion here -- PRAGMA key having already run without throwing
        // is implicit in DatabaseOpener.open completing this far, since it
        // executes that statement before calling the probe.
        expect(probe.checkedDatabases, hasLength(1));
        expect(probe.checkedDatabases.single, same(db));

        await db.close();
      },
    );

    test('throws StorageException(CIPHER_MISSING) when the probe reports no cipher', () async {
      final probe = FakeCipherProbe(active: false);

      await expectLater(
        DatabaseOpener.open(
          dbKey: _testDbKey,
          probe: probe,
          file: File('${tempDir.path}/fake_missing.db'),
        ),
        throwsA(
          isA<StorageException>().having(
            (e) => e.code,
            'code',
            'CIPHER_MISSING',
          ),
        ),
      );

      // The probe must still have been consulted -- the exception has to
      // come from DatabaseOpener acting on what the probe reported, not
      // from some other failure path.
      expect(probe.checkedDatabases, hasLength(1));
    });

    test('RealCipherProbe reports the cipher genuinely active against the '
        'real SQLite3MultipleCiphers connection the pubspec.yaml build hook '
        'resolves', () async {
      // No FakeCipherProbe here: this is the one test in this suite that
      // exercises RealCipherProbe.assertCipherActive against an actual
      // connection instead of standing in for it, which is what proves
      // the pubspec.yaml `hooks: user_defines: sqlite3: source: sqlite3mc`
      // wiring genuinely resolved a cipher-capable SQLite3MultipleCiphers
      // build on this machine rather than silently falling back to plain
      // sqlite3 (which would make `PRAGMA cipher_salt` return no rows,
      // and this test would fail with CIPHER_MISSING).
      final db = await DatabaseOpener.open(
        dbKey: _testDbKey,
        probe: const RealCipherProbe(),
        file: File('${tempDir.path}/real_cipher.db'),
      );

      await db.close();
    });

    test('the on-disk file is genuinely encrypted -- reopening it with the '
        'wrong key fails to read', () async {
      final file = File('${tempDir.path}/wrong_key_check.db');

      final created = await DatabaseOpener.open(
        dbKey: _testDbKey,
        probe: const RealCipherProbe(),
        file: file,
      );
      await created
          .into(created.syncStates)
          .insert(
            SyncStatesCompanion.insert(
              entity: 'booking',
              updatedAt: DateTime.utc(2026, 1, 1),
            ),
          );
      await created.close();

      // A different (also well-formed, 64-hex-char) key, applied through
      // the exact same DatabaseOpener.open path production code uses. If
      // the file on disk were actually plaintext (build hook silently not
      // active), this reopen would succeed regardless of which key is
      // supplied -- that's precisely the false-negative this test guards
      // against.
      //
      // In practice this fails even earlier than a `select` on our own
      // tables: drift's own migration bookkeeping reads `PRAGMA
      // user_version` the moment anything touches the database (here,
      // triggered by RealCipherProbe's own query), and that read itself
      // fails against a wrong-keyed encrypted file -- so the exception
      // comes out of `DatabaseOpener.open` itself, not a later query.
      // That is *stronger* evidence of genuine encryption, not weaker:
      // even the most basic header-level read is unreadable, exactly
      // like the "file is not a database" symptom SQLCipher-family docs
      // describe for a wrong key.
      await expectLater(
        DatabaseOpener.open(
          dbKey: _wrongDbKey,
          probe: const RealCipherProbe(),
          file: file,
        ),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('DatabaseOpener.applyKey -- the key never reaches an exception', () {
    test('applies the key as SQLCipher\'s raw blob literal, once', () {
      final statements = <String>[];

      DatabaseOpener.applyKey(statements.add, _testDbKey);

      expect(statements, ['PRAGMA key = "x\'$_testDbKey\'";']);
    });

    test(
      'a rejected key surfaces as a bare StorageException(CIPHER_KEY_REJECTED) '
      'whose toString() does not contain the key',
      () {
        // Shaped exactly like what package:sqlite3 really throws out of
        // `execute`: `SqliteException.causingStatement` is set to the SQL
        // that failed, and its `toString()` appends that SQL under
        // "Causing statement:" (verified against the resolved sqlite3
        // 3.5.1 source). Here that SQL *is* the database encryption key.
        void execute(String sql) => throw SqliteException(
          extendedResultCode: 26,
          message: 'file is not a database',
          causingStatement: sql,
        );

        // Sanity check on the premise, so this test cannot quietly become
        // vacuous if sqlite3's formatting ever changes: the exception being
        // swallowed genuinely does render the key.
        expect(
          SqliteException(
            extendedResultCode: 26,
            message: 'file is not a database',
            causingStatement: 'PRAGMA key = "x\'$_testDbKey\'";',
          ).toString(),
          contains(_testDbKey),
          reason: 'the leak this catch exists to stop has to be real',
        );

        Object? thrown;
        try {
          DatabaseOpener.applyKey(execute, _testDbKey);
        } catch (error) {
          thrown = error;
        }

        expect(
          thrown,
          isA<StorageException>().having(
            (e) => e.code,
            'code',
            'CIPHER_KEY_REJECTED',
          ),
        );
        // The actual assertion. `bootstrap()`'s catch block passes whatever
        // escapes `DatabaseOpener.open` to `CrashReporter.report`, which is
        // not gated on kReleaseMode -- so anything rendered here would be
        // uploaded off-device the moment a real reporting vendor fills that
        // slot.
        expect(thrown.toString(), isNot(contains(_testDbKey)));
        expect((thrown! as StorageException).debugMessage, isNull);
      },
    );
  });
}
