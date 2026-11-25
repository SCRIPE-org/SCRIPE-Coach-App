import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scripe_coach/core/auth/token_vault.dart';

class MockFlutterSecureStorage extends Mock implements FlutterSecureStorage {}

void main() {
  late MockFlutterSecureStorage storage;
  late TokenVault vault;

  setUp(() {
    storage = MockFlutterSecureStorage();
    vault = TokenVault(storage);
  });

  group('readSession', () {
    test('returns null and clears when storage decrypt fails', () async {
      when(() => storage.read(key: any(named: 'key')))
          .thenThrow(PlatformException(code: 'x'));
      when(() => storage.delete(key: any(named: 'key')))
          .thenAnswer((_) async {});

      expect(await vault.readSession(), isNull);
      verify(() => storage.delete(key: 'access_token')).called(1);
    });

    test('returns null when nothing is stored (fresh install)', () async {
      when(() => storage.read(key: any(named: 'key')))
          .thenAnswer((_) async => null);

      expect(await vault.readSession(), isNull);
    });

    test('returns the stored session when all fields are present', () async {
      final expiresAt = DateTime.utc(2026, 1, 1, 12);
      when(() => storage.read(key: 'access_token'))
          .thenAnswer((_) async => 'the-access-token');
      when(() => storage.read(key: 'refresh_token'))
          .thenAnswer((_) async => 'the-refresh-token');
      when(() => storage.read(key: 'access_expires_at'))
          .thenAnswer((_) async => expiresAt.toIso8601String());

      final session = await vault.readSession();

      expect(session, isNotNull);
      expect(session!.accessToken, 'the-access-token');
      expect(session.refreshToken, 'the-refresh-token');
      expect(session.accessExpiresAt, expiresAt);
    });

    test(
      'returns null and clears when the stored timestamp is unparseable',
      () async {
        when(() => storage.read(key: 'access_token'))
            .thenAnswer((_) async => 'the-access-token');
        when(() => storage.read(key: 'refresh_token'))
            .thenAnswer((_) async => 'the-refresh-token');
        when(() => storage.read(key: 'access_expires_at'))
            .thenAnswer((_) async => 'not-a-date');
        when(() => storage.delete(key: any(named: 'key')))
            .thenAnswer((_) async {});

        expect(await vault.readSession(), isNull);
        verify(() => storage.delete(key: 'access_token')).called(1);
      },
    );
  });

  group('obtainDbKey', () {
    test('creates a 256-bit hex key on first call, stable after', () async {
      final backing = <String, String>{};
      when(() => storage.read(key: 'db_key'))
          .thenAnswer((_) async => backing['db_key']);
      when(
        () => storage.write(
          key: 'db_key',
          value: any(named: 'value'),
        ),
      ).thenAnswer((invocation) async {
        backing['db_key'] = invocation.namedArguments[#value] as String;
      });

      final first = await vault.obtainDbKey();
      final second = await vault.obtainDbKey();

      expect(first, second);
      // 256 bits = 32 bytes = 64 hex characters.
      expect(first.length, 64);
      expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(first), isTrue);
      verify(
        () => storage.write(
          key: 'db_key',
          value: any(named: 'value'),
        ),
      ).called(1);
    });
  });

  group('obtainDeviceId', () {
    test('creates a uuid v4 once, stable after', () async {
      final backing = <String, String>{};
      when(() => storage.read(key: 'device_id'))
          .thenAnswer((_) async => backing['device_id']);
      when(
        () => storage.write(
          key: 'device_id',
          value: any(named: 'value'),
        ),
      ).thenAnswer((invocation) async {
        backing['device_id'] = invocation.namedArguments[#value] as String;
      });

      final first = await vault.obtainDeviceId();
      final second = await vault.obtainDeviceId();

      expect(first, second);
      expect(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(first),
        isTrue,
      );
      verify(
        () => storage.write(
          key: 'device_id',
          value: any(named: 'value'),
        ),
      ).called(1);
    });
  });

  group('purgeAll', () {
    test('deletes every scoped key including db_key', () async {
      when(() => storage.delete(key: any(named: 'key')))
          .thenAnswer((_) async {});

      await vault.purgeAll();

      for (final key in [
        'access_token',
        'refresh_token',
        'access_expires_at',
        'db_key',
        'device_id',
        'last_subject',
      ]) {
        verify(() => storage.delete(key: key)).called(1);
      }
    });
  });

  group('isEmpty', () {
    test('true when every scoped key reads back null', () async {
      when(() => storage.read(key: any(named: 'key')))
          .thenAnswer((_) async => null);

      expect(await vault.isEmpty(), isTrue);
    });

    test('false when any scoped key still has a value (db_key)', () async {
      when(() => storage.read(key: 'access_token'))
          .thenAnswer((_) async => null);
      when(() => storage.read(key: 'refresh_token'))
          .thenAnswer((_) async => null);
      when(() => storage.read(key: 'access_expires_at'))
          .thenAnswer((_) async => null);
      when(() => storage.read(key: 'db_key'))
          .thenAnswer((_) async => 'still-here');
      when(() => storage.read(key: 'device_id')).thenAnswer((_) async => null);
      when(() => storage.read(key: 'last_subject'))
          .thenAnswer((_) async => null);

      expect(await vault.isEmpty(), isFalse);
    });

    test('false (not thrown) when storage cannot be read at all -- emptiness '
        'is not confirmed, so it must not be reported as confirmed', () async {
      when(() => storage.read(key: any(named: 'key')))
          .thenThrow(PlatformException(code: 'x'));

      expect(await vault.isEmpty(), isFalse);
    });

    test('never writes -- unlike obtainDbKey/obtainDeviceId', () async {
      when(() => storage.read(key: any(named: 'key')))
          .thenAnswer((_) async => null);

      await vault.isEmpty();

      verifyNever(
        () => storage.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      );
    });
  });

  group('platform options', () {
    test('androidOptions pins resetOnError to false '
        '(native auto-delete-on-decrypt-failure would otherwise silently '
        'defeat obtainDbKey/obtainDeviceId\'s never-regenerate doctrine)', () {
      // This isn't a mocktail interaction test: TokenVault deliberately
      // never passes aOptions/iOptions per call (see createStorage()'s
      // doc comment for why), so there is no storage.read/write/delete
      // invocation to intercept these options on. Instead this asserts
      // directly on the real AndroidOptions value object TokenVault
      // constructs -- toMap() is the only public window into its
      // otherwise-private fields, and is exactly what the native
      // platform channel serializes and reads resetOnError from.
      final map = TokenVault.androidOptions.toMap();
      expect(
        map['resetOnError'],
        'false',
        reason:
            'resetOnError: true (the package default) makes the native '
            'Android layer silently delete a corrupted key and return '
            'null instead of throwing PlatformException on decrypt '
            'failure -- see the doc comment on androidOptions.',
      );
    });
  });

  group('JWT subject tracking (last_subject)', () {
    test('saveSession extracts sub from JWT and readLastSubject survives clearSession', () async {
      final backing = <String, String>{};
      when(
        () => storage.read(key: any(named: 'key')),
      ).thenAnswer((inv) async => backing[inv.namedArguments[#key] as String]);
      when(
        () => storage.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      ).thenAnswer((inv) async {
        backing[inv.namedArguments[#key] as String] =
            inv.namedArguments[#value] as String;
      });
      when(() => storage.delete(key: any(named: 'key')))
          .thenAnswer((inv) async {
            backing.remove(inv.namedArguments[#key] as String);
          });

      final payload = base64Url
          .encode(
            utf8.encode(jsonEncode({'sub': 'coach-42', 'admin': 'false'})),
          )
          .replaceAll('=', '');
      final jwt = 'hdr.$payload.sig';

      await vault.saveSession(
        accessToken: jwt,
        refreshToken: 'refresh-1',
        accessExpiresAt: DateTime.utc(2027),
      );
      expect(await vault.readLastSubject(), 'coach-42');

      await vault.clearSession();
      expect(await vault.readSession(), isNull);
      expect(await vault.readLastSubject(), 'coach-42');

      await vault.purgeAll();
      expect(await vault.readLastSubject(), isNull);
    });
  });
}
