import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/device/inactivity_service.dart';

void main() {
  late DateTime current;
  DateTime fakeNow() => current;

  late int lockCalls;
  late int reauthCalls;
  late InactivityService service;

  setUp(() {
    current = DateTime.utc(2026, 1, 1, 12);
    lockCalls = 0;
    reauthCalls = 0;
    service = InactivityService(
      lockAfter: const Duration(minutes: 5),
      reauthAfter: const Duration(minutes: 15),
      onLock: () => lockCalls++,
      onReauthRequired: () => reauthCalls++,
      now: fakeNow,
    );
  });

  tearDown(() {
    // The service owns a real internal Timer.periodic that drives
    // checkIdle() automatically in production; every test must cancel it
    // so the periodic timer never lingers past the test.
    service.dispose();
  });

  group('lock threshold (5 min)', () {
    test('does not fire onLock before 5 minutes idle', () {
      current = current.add(const Duration(minutes: 4, seconds: 59));
      service.checkIdle();

      expect(lockCalls, 0);
    });

    test('fires onLock at exactly 5 minutes idle (boundary)', () {
      current = current.add(const Duration(minutes: 5));
      service.checkIdle();

      expect(lockCalls, 1);
    });

    test('does not re-fire onLock on a repeated check without touch()', () {
      current = current.add(const Duration(minutes: 5));
      service.checkIdle();
      service.checkIdle();
      current = current.add(const Duration(minutes: 1));
      service.checkIdle();

      expect(lockCalls, 1);
    });
  });

  group('touch()', () {
    test('resets the idle clock, preventing onLock at the original mark', () {
      current = current.add(const Duration(minutes: 4));
      service.touch(); // well within the window -- resets elapsed to 0

      current = current.add(const Duration(minutes: 4, seconds: 59));
      service.checkIdle();

      expect(lockCalls, 0);
    });

    test('allows onLock to fire again for a fresh idle period', () {
      current = current.add(const Duration(minutes: 5));
      service.checkIdle();
      expect(lockCalls, 1);

      service.touch();
      current = current.add(const Duration(minutes: 5));
      service.checkIdle();

      expect(lockCalls, 2);
    });
  });

  group('reauth threshold (15 min)', () {
    test('does not fire onReauthRequired before 15 minutes idle', () {
      current = current.add(const Duration(minutes: 14, seconds: 59));
      service.checkIdle();

      expect(reauthCalls, 0);
    });

    test('fires onReauthRequired at exactly 15 minutes idle (boundary)', () {
      current = current.add(const Duration(minutes: 15));
      service.checkIdle();

      expect(reauthCalls, 1);
    });

    test('fires both onLock and onReauthRequired if 15 minutes pass without an '
        'intermediate check', () {
      current = current.add(const Duration(minutes: 15));
      service.checkIdle();

      expect(lockCalls, 1);
      expect(reauthCalls, 1);
    });

    test('reauth firing does not re-fire an already-fired lock', () {
      current = current.add(const Duration(minutes: 5));
      service.checkIdle();
      expect(lockCalls, 1);

      current = current.add(const Duration(minutes: 10)); // 15 min total
      service.checkIdle();

      expect(lockCalls, 1);
      expect(reauthCalls, 1);
    });
  });
}
