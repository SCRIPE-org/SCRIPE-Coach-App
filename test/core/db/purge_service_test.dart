import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scripe_coach/core/auth/token_vault.dart';
import 'package:scripe_coach/core/db/purge_service.dart';

class MockTokenVault extends Mock implements TokenVault {}

void main() {
  late MockTokenVault vault;
  late Directory tempDir;
  late List<String> callOrder;
  late PurgeService service;

  setUp(() async {
    vault = MockTokenVault();
    tempDir = await Directory.systemTemp.createTemp('scripe_coach_purge_test');
    callOrder = [];

    when(() => vault.purgeAll()).thenAnswer((_) async {
      callOrder.add('vault.purgeAll');
    });
    when(() => vault.isEmpty()).thenAnswer((_) async => true);

    service = PurgeService(
      vault: vault,
      dbDirectory: () async => tempDir,
      closeDatabase: () async {
        callOrder.add('closeDatabase');
      },
    );
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('deletes coach.db, coach.db-wal, coach.db-shm, and the attachment '
      'cache dir, and purges the vault', () async {
    File('${tempDir.path}/coach.db').writeAsStringSync('fake-db-bytes');
    File('${tempDir.path}/coach.db-wal').writeAsStringSync('fake-wal-bytes');
    File('${tempDir.path}/coach.db-shm').writeAsStringSync('fake-shm-bytes');
    final attachmentDir = Directory('${tempDir.path}/attachments')
      ..createSync();
    File('${attachmentDir.path}/cached_photo.jpg')
        .writeAsStringSync('fake-image-bytes');

    await service.purge();

    expect(File('${tempDir.path}/coach.db').existsSync(), isFalse);
    expect(File('${tempDir.path}/coach.db-wal').existsSync(), isFalse);
    expect(File('${tempDir.path}/coach.db-shm').existsSync(), isFalse);
    expect(attachmentDir.existsSync(), isFalse);
    verify(() => vault.purgeAll()).called(1);
  });

  test('orders operations as: vault purge -> close DB -> delete files '
      '(vault purge, the actual crypto-shred, happens first and '
      'unconditionally)', () async {
    await service.purge();

    expect(callOrder, ['vault.purgeAll', 'closeDatabase']);
  });

  test('the vault is purged even when closing the database throws '
      '(the key is destroyed regardless of what best-effort cleanup does '
      'afterward)', () async {
    final throwingService = PurgeService(
      vault: vault,
      dbDirectory: () async => tempDir,
      closeDatabase: () async {
        callOrder.add('closeDatabase');
        throw Exception('db close boom');
      },
    );

    await expectLater(throwingService.purge(), throwsA(isA<Exception>()));

    // The vault purge already ran -- and ran first -- before the
    // exception interrupted the rest of the cleanup.
    expect(callOrder, ['vault.purgeAll', 'closeDatabase']);
    verify(() => vault.purgeAll()).called(1);
  });

  test('tolerates a purge when no DB files or attachment cache dir exist yet '
      '(nothing to delete is not an error)', () async {
    await service.purge();

    verify(() => vault.purgeAll()).called(1);
  });

  group('verifyShredded', () {
    test('true when both DB files are gone and the vault is empty', () async {
      when(() => vault.isEmpty()).thenAnswer((_) async => true);

      expect(await service.verifyShredded(), isTrue);
    });

    test(
      'false when a DB file still exists, even though the vault is empty',
      () async {
        File('${tempDir.path}/coach.db').writeAsStringSync('still here');
        when(() => vault.isEmpty()).thenAnswer((_) async => true);

        expect(await service.verifyShredded(), isFalse);
      },
    );

    test('false when only the -wal sidecar file still exists', () async {
      File('${tempDir.path}/coach.db-wal').writeAsStringSync('still here');
      when(() => vault.isEmpty()).thenAnswer((_) async => true);

      expect(await service.verifyShredded(), isFalse);
    });

    test(
      'false when the vault is not empty, even though all DB files are gone',
      () async {
        when(() => vault.isEmpty()).thenAnswer((_) async => false);

        expect(await service.verifyShredded(), isFalse);
      },
    );

    test('true after a real purge() run against on-disk files', () async {
      File('${tempDir.path}/coach.db').writeAsStringSync('db');
      File('${tempDir.path}/coach.db-wal').writeAsStringSync('wal');
      File('${tempDir.path}/coach.db-shm').writeAsStringSync('shm');

      await service.purge();

      expect(await service.verifyShredded(), isTrue);
    });
  });
}
