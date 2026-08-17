import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:scripe_coach/app/scripe_coach_app.dart';
import 'package:scripe_coach/core/device/inactivity_service.dart';
import 'package:scripe_coach/core/router/auth_redirect.dart';

/// Drives a real [InactivityService] through a real [ActivityDetector], so
/// these tests assert on the actual idle clock rather than on a stand-in
/// callback counter.
void main() {
  const lockAfter = Duration(minutes: 5);
  const reauthAfter = Duration(minutes: 15);
  final start = DateTime.utc(2026, 8, 17, 9);

  late DateTime now;
  late List<String> fired;
  late InactivityService service;
  late GoRouter router;

  setUp(() {
    now = start;
    fired = <String>[];
    service = InactivityService(
      lockAfter: lockAfter,
      reauthAfter: reauthAfter,
      onLock: () => fired.add('lock'),
      onReauthRequired: () => fired.add('reauth'),
      now: () => now,
    );
    // Cancel the internal 1-second real-time poll immediately. `dispose()`
    // only touches that timer -- `touch()` and `checkIdle()` keep working --
    // so the tests drive `checkIdle()` themselves against the injected
    // clock, and `pumpAndSettle`'s fake-async advance can never fire the
    // poll and make an assertion depend on frame timing.
    service.dispose();

    router = GoRouter(
      initialLocation: homePath,
      routes: [
        GoRoute(
          path: homePath,
          builder: (context, state) =>
              const Scaffold(body: Center(child: Text('home'))),
        ),
        GoRoute(
          path: lockedPath,
          builder: (context, state) =>
              const Scaffold(body: Center(child: Text('locked'))),
        ),
      ],
    );
  });

  tearDown(() {
    router.dispose();
  });

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => ActivityDetector(
          router: router,
          onActivity: service.touch,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapAnywhere(WidgetTester tester) =>
      tester.tapAt(tester.getCenter(find.byType(Scaffold)));

  testWidgets('activity on a normal route resets the idle clock', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.text('home'), findsOneWidget);

    now = start.add(const Duration(minutes: 4));
    await tapAnywhere(tester);

    // Eight minutes since launch, but only four since the tap. Without the
    // reset the 5-minute lock tier would already have fired.
    now = start.add(const Duration(minutes: 8));
    service.checkIdle();

    expect(fired, isEmpty);
  });

  testWidgets(
    'a steady tap cadence on a normal route keeps the reauth tier at bay',
    (tester) async {
      await pumpApp(tester);

      now = start.add(const Duration(minutes: 6));
      await tapAnywhere(tester);
      now = start.add(const Duration(minutes: 12));
      await tapAnywhere(tester);

      // 16 minutes since launch -- past `reauthAfter` -- but only 4 minutes
      // since the last real interaction, so neither tier may fire.
      now = start.add(const Duration(minutes: 16));
      service.checkIdle();

      expect(fired, isEmpty);
    },
  );

  testWidgets(
    'the same tap cadence on /locked does NOT reset the clock, so the '
    'forced-reauth tier still escalates',
    (tester) async {
      await pumpApp(tester);
      router.go(lockedPath);
      await tester.pumpAndSettle();
      expect(find.text('locked'), findsOneWidget);

      // Identical cadence to the test above -- the only difference is the
      // route. Tapping the lock screen must not count as activity, or the
      // escalation tier could be deferred forever by idle tapping.
      now = start.add(const Duration(minutes: 6));
      await tapAnywhere(tester);
      now = start.add(const Duration(minutes: 12));
      await tapAnywhere(tester);

      now = start.add(const Duration(minutes: 16));
      service.checkIdle();

      expect(fired, contains('reauth'));
    },
  );
}
