import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/sync/offline_lease.dart';

class MockFlutterSecureStorage extends Mock implements FlutterSecureStorage {}

void _wireInMemoryStorage(
  MockFlutterSecureStorage storage,
  Map<String, String> backing,
) {
  when(() => storage.read(key: any(named: 'key')))
      .thenAnswer((inv) async => backing[inv.namedArguments[#key] as String]);
  when(
    () => storage.write(
      key: any(named: 'key'),
      value: any(named: 'value'),
    ),
  ).thenAnswer((inv) async {
    backing[inv.namedArguments[#key] as String] =
        inv.namedArguments[#value] as String;
  });
  when(() => storage.delete(key: any(named: 'key'))).thenAnswer((inv) async {
    backing.remove(inv.namedArguments[#key] as String);
  });
}

void main() {
  late MockFlutterSecureStorage storage;
  late OfflineLease lease;
  late Map<String, String> backing;

  setUp(() {
    storage = MockFlutterSecureStorage();
    backing = <String, String>{};
    _wireInMemoryStorage(storage, backing);
    lease = OfflineLease(storage);
  });

  group('check', () {
    test('is active strictly before the stored horizon', () async {
      final horizon = DateTime.utc(2026, 1, 8);
      backing['offline_lease_max_offline_until'] = horizon.toIso8601String();

      final status = await lease.check(
        horizon.subtract(const Duration(milliseconds: 1)),
      );

      expect(status, LeaseStatus.active);
    });

    test('is expired at exactly the stored horizon (boundary)', () async {
      final horizon = DateTime.utc(2026, 1, 8);
      backing['offline_lease_max_offline_until'] = horizon.toIso8601String();

      final status = await lease.check(horizon);

      expect(status, LeaseStatus.expired);
    });

    test('is expired one millisecond past the stored horizon', () async {
      final horizon = DateTime.utc(2026, 1, 8);
      backing['offline_lease_max_offline_until'] = horizon.toIso8601String();

      final status = await lease.check(
        horizon.add(const Duration(milliseconds: 1)),
      );

      expect(status, LeaseStatus.expired);
    });

    test('is active when no lease has ever been renewed', () async {
      final status = await lease.check(DateTime.utc(2026, 1, 1));

      expect(status, LeaseStatus.active);
    });

    test('is expired when last_seen_utc exists without max_offline_until '
        '(inconsistent state fails closed)', () async {
      backing['offline_lease_last_seen_utc'] = DateTime.utc(
        2026,
        1,
        1,
      ).toIso8601String();

      final status = await lease.check(DateTime.utc(2026, 1, 1));

      expect(status, LeaseStatus.expired);
    });

    test(
      'is expired when the stored value is unparseable (fail closed)',
      () async {
        backing['offline_lease_max_offline_until'] = 'not-a-date';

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

    test(
      'detects backward wall-clock tampering past tolerance and fails closed',
      () async {
        final t0 = DateTime.utc(2026, 1, 1, 12, 0);
        await lease.renewWithDefaultHorizon(t0);

        final t1 = t0.add(const Duration(hours: 6));
        expect(await lease.check(t1), LeaseStatus.active);

        // Roll the clock back by 2 hours (exceeding the 5-minute tolerance).
        final rolledBack = t1.subtract(const Duration(hours: 2));
        expect(await lease.check(rolledBack), LeaseStatus.expired);
      },
    );

    test('allows minor jitter within clockRollbackTolerance', () async {
      final t0 = DateTime.utc(2026, 1, 1, 12, 0);
      await lease.renewWithDefaultHorizon(t0);

      final t1 = t0.add(const Duration(hours: 6));
      expect(await lease.check(t1), LeaseStatus.active);

      final slightSkew = t1.subtract(const Duration(minutes: 2));
      expect(await lease.check(slightSkew), LeaseStatus.active);
    });
  });

  group('renew', () {
    test(
      'clamps requested cutoff to now + maxHorizon (bounded offline cap)',
      () async {
        final now = DateTime.utc(2026, 1, 1, 12, 0);
        final oversized = now.add(const Duration(days: 30));

        await lease.renew(oversized, now: now);

        expect(
          backing['offline_lease_max_offline_until'],
          now.add(const Duration(hours: 24)).toIso8601String(),
        );
        expect(backing['offline_lease_last_seen_utc'], now.toIso8601String());
      },
    );

    test('persists a shorter cutoff verbatim when inside maxHorizon', () async {
      final now = DateTime.utc(2026, 1, 1, 12, 0);
      final cutoff = now.add(const Duration(hours: 6));

      await lease.renew(cutoff, now: now);

      expect(
        backing['offline_lease_max_offline_until'],
        cutoff.toIso8601String(),
      );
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
    test('renews using now + the configured bounded default horizon', () async {
      final customLease = OfflineLease(
        storage,
        defaultHorizon: const Duration(hours: 8),
        maxHorizon: const Duration(hours: 12),
      );
      final now = DateTime.utc(2026, 1, 1);

      await customLease.renewWithDefaultHorizon(now);

      expect(
        backing['offline_lease_max_offline_until'],
        now.add(const Duration(hours: 8)).toIso8601String(),
      );
    });

    test('defaults to a strictly bounded 24-hour horizon', () {
      expect(lease.defaultHorizon, const Duration(hours: 24));
      expect(lease.maxHorizon, const Duration(hours: 24));
    });

    test('clear deletes both cutoff and last-seen watermark', () async {
      await lease.renewWithDefaultHorizon(DateTime.utc(2026, 1, 1));
      expect(backing, isNotEmpty);

      await lease.clear();
      expect(backing, isEmpty);
    });
  });
}
