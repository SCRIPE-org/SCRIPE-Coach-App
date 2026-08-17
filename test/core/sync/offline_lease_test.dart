import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/sync/offline_lease.dart';

class MockFlutterSecureStorage extends Mock implements FlutterSecureStorage {}

void main() {
  late MockFlutterSecureStorage storage;
  late OfflineLease lease;

  setUp(() {
    storage = MockFlutterSecureStorage();
    lease = OfflineLease(storage);
  });

  group('check', () {
    test('is active strictly before the stored horizon', () async {
      final horizon = DateTime.utc(2026, 1, 8);
      when(() => storage.read(key: any(named: 'key')))
          .thenAnswer((_) async => horizon.toIso8601String());

      final status = await lease.check(
        horizon.subtract(const Duration(milliseconds: 1)),
      );

      expect(status, LeaseStatus.active);
    });

    test('is expired at exactly the stored horizon (boundary)', () async {
      final horizon = DateTime.utc(2026, 1, 8);
      when(() => storage.read(key: any(named: 'key')))
          .thenAnswer((_) async => horizon.toIso8601String());

      final status = await lease.check(horizon);

      expect(status, LeaseStatus.expired);
    });

    test('is expired one millisecond past the stored horizon', () async {
      final horizon = DateTime.utc(2026, 1, 8);
      when(() => storage.read(key: any(named: 'key')))
          .thenAnswer((_) async => horizon.toIso8601String());

      final status = await lease.check(
        horizon.add(const Duration(milliseconds: 1)),
      );

      expect(status, LeaseStatus.expired);
    });

    test('is active when no lease has ever been renewed', () async {
      when(() => storage.read(key: any(named: 'key')))
          .thenAnswer((_) async => null);

      final status = await lease.check(DateTime.utc(2026, 1, 1));

      expect(status, LeaseStatus.active);
    });

    test(
      'is expired when the stored value is unparseable (fail closed)',
      () async {
        when(() => storage.read(key: any(named: 'key')))
            .thenAnswer((_) async => 'not-a-date');

        final status = await lease.check(DateTime.utc(2026, 1, 1));

        expect(status, LeaseStatus.expired);
      },
    );

    test('is expired when storage cannot be read (fail closed)', () async {
      when(() => storage.read(key: any(named: 'key')))
          .thenThrow(PlatformException(code: 'x'));

      final status = await lease.check(DateTime.utc(2026, 1, 1));

      expect(status, LeaseStatus.expired);
    });
  });

  group('renew', () {
    test('writes the exact UTC iso8601 cutoff under the lease key', () async {
      when(
        () => storage.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      ).thenAnswer((_) async {});

      final cutoff = DateTime.utc(2026, 1, 8, 12, 30);
      await lease.renew(cutoff);

      verify(
        () => storage.write(
          key: 'offline_lease_max_offline_until',
          value: cutoff.toIso8601String(),
        ),
      ).called(1);
    });

    test('throws StorageException when the write fails', () async {
      when(
        () => storage.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      ).thenThrow(PlatformException(code: 'x'));

      expect(
        () => lease.renew(DateTime.utc(2026, 1, 1)),
        throwsA(isA<StorageException>()),
      );
    });
  });

  group('renewWithDefaultHorizon', () {
    test('renews using now + the configured default horizon', () async {
      when(
        () => storage.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      ).thenAnswer((_) async {});

      final customLease = OfflineLease(
        storage,
        defaultHorizon: const Duration(days: 3),
      );
      final now = DateTime.utc(2026, 1, 1);

      await customLease.renewWithDefaultHorizon(now);

      verify(
        () => storage.write(
          key: 'offline_lease_max_offline_until',
          value: now.add(const Duration(days: 3)).toIso8601String(),
        ),
      ).called(1);
    });

    test('defaults to a 7-day horizon', () {
      expect(lease.defaultHorizon, const Duration(days: 7));
    });
  });
}
