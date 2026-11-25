import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scripe_coach/core/auth/token_vault.dart';
import 'package:scripe_coach/core/db/database_manager.dart';
import 'package:scripe_coach/core/db/database_opener.dart';
import 'package:scripe_coach/core/db/purge_service.dart';
import 'package:scripe_coach/core/sync/outbox_repository.dart';

class _MockSecureStorage extends Mock implements FlutterSecureStorage {}

void main() {
  late Directory tempDir;
  late Map<String, String> secureBacking;
  late _MockSecureStorage storage;
  late TokenVault vault;
  late DatabaseManager dbManager;
  late PurgeService purgeService;
  late OutboxRepository outboxRepository;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('scripe_coach_reopen_test');
    secureBacking = <String, String>{};
    storage = _MockSecureStorage();

    when(() => storage.read(key: any(named: 'key'))).thenAnswer(
      (inv) async => secureBacking[inv.namedArguments[#key] as String],
    );
    when(
      () => storage.write(
        key: any(named: 'key'),
        value: any(named: 'value'),
      ),
    ).thenAnswer((inv) async {
      secureBacking[inv.namedArguments[#key] as String] =
          inv.namedArguments[#value] as String;
    });
    when(() => storage.delete(key: any(named: 'key'))).thenAnswer((inv) async {
      secureBacking.remove(inv.namedArguments[#key] as String);
    });

    vault = TokenVault(storage);
    dbManager = DatabaseManager(
      openDatabase: () async {
        final key = await vault.obtainDbKey();
        return DatabaseOpener.open(
          dbKey: key,
          probe: const RealCipherProbe(),
          file: File('${tempDir.path}/${PurgeService.dbFileName}'),
        );
      },
    );
    purgeService = PurgeService(
      vault: vault,
      dbDirectory: () async => tempDir,
      closeDatabase: dbManager.close,
    );
    outboxRepository = OutboxRepository.managed(dbManager);
  });

  tearDown(() async {
    await dbManager.dispose();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'AppDatabase re-opens cleanly with a fresh 256-bit key in the same '
    'process after PurgeService.purge() crypto-shreds the previous database',
    () async {
      final firstDb = await dbManager.ensureOpen();
      final firstKey = await vault.obtainDbKey();
      expect(dbManager.isOpen, isTrue);

      await firstDb.transaction(() async {
        await outboxRepository.enqueueInTransaction(
          firstDb,
          const OutboxOp(
            operationId: 'op-before-purge',
            entity: 'attendance',
            payload: {'present': true},
            ownerSubject: 'coach-1',
          ),
        );
      });
      expect(await outboxRepository.countUnsynced(), 1);

      final shredded = await purgeService.purge();
      expect(shredded, isTrue);
      expect(dbManager.isOpen, isFalse);
      expect(dbManager.currentOrNull, isNull);
      expect(
        File('${tempDir.path}/${PurgeService.dbFileName}').existsSync(),
        isFalse,
      );

      // Re-authentication in the same app process calls ensureOpen() again.
      final reopenedDb = await dbManager.ensureOpen();
      final secondKey = await vault.obtainDbKey();

      expect(dbManager.isOpen, isTrue);
      expect(reopenedDb, isNot(same(firstDb)));
      expect(secondKey, isNot(equals(firstKey)));
      expect(await outboxRepository.countUnsynced(), 0);

      // Fresh encrypted database supports read/write operations cleanly.
      await reopenedDb.transaction(() async {
        await outboxRepository.enqueueInTransaction(
          reopenedDb,
          const OutboxOp(
            operationId: 'op-after-relogin',
            entity: 'evaluation',
            payload: {'score': 9},
            ownerSubject: 'coach-2',
          ),
        );
      });

      final pending = await outboxRepository.pending().first;
      expect(pending.map((e) => e.id).toList(), ['op-after-relogin']);
    },
  );
}
