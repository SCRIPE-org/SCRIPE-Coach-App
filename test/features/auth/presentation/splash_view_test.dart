import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scripe_coach/core/auth/auth_bloc.dart';
import 'package:scripe_coach/core/auth/auth_event.dart';
import 'package:scripe_coach/core/auth/auth_state.dart';
import 'package:scripe_coach/core/db/purge_service.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';
import 'package:scripe_coach/core/sync/offline_lease.dart';
import 'package:scripe_coach/core/theme/app_theme.dart';
import 'package:scripe_coach/features/auth/presentation/views/splash_view.dart';

class MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

class MockOfflineLease extends Mock implements OfflineLease {}

class MockPurgeService extends Mock implements PurgeService {}

void main() {
  late MockAuthBloc authBloc;
  late MockOfflineLease offlineLease;
  late MockPurgeService purgeService;

  setUpAll(() {
    registerFallbackValue(DateTime.utc(2020));
  });

  setUp(() {
    authBloc = MockAuthBloc();
    offlineLease = MockOfflineLease();
    purgeService = MockPurgeService();
    whenListen(
      authBloc,
      const Stream<AuthState>.empty(),
      initialState: const AuthUnknown(),
    );
  });

  Future<void> pumpSplashView(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<AuthBloc>.value(
          value: authBloc,
          child: SplashView(
            offlineLease: offlineLease,
            purgeService: purgeService,
          ),
        ),
      ),
    );
  }

  testWidgets(
    'dispatches AppStarted and, when the lease is still active, never purges',
    (tester) async {
      when(() => offlineLease.check(any()))
          .thenAnswer((_) async => LeaseStatus.active);

      await pumpSplashView(tester);
      // Not pumpAndSettle: the "still loading" branch renders
      // AppLoadingSpinner, whose CircularProgressIndicator animates
      // indefinitely (there's no router in this isolated widget test to
      // ever navigate away), so pumpAndSettle would time out waiting for
      // animation that is never going to stop. A few discrete pumps is
      // enough to flush the mocked Future chain (check -> maybe purge ->
      // maybe a second AppStarted).
      await tester.pump();
      await tester.pump();
      await tester.pump();

      verify(() => authBloc.add(const AppStarted())).called(1);
      verifyNever(() => purgeService.purge());
    },
  );

  testWidgets(
    'an expired lease purges local data, then re-dispatches AppStarted to '
    'resettle auth state off the now-cleared session',
    (tester) async {
      when(() => offlineLease.check(any()))
          .thenAnswer((_) async => LeaseStatus.expired);
      when(() => purgeService.purge()).thenAnswer((_) async => true);

      await pumpSplashView(tester);
      // Not pumpAndSettle: the "still loading" branch renders
      // AppLoadingSpinner, whose CircularProgressIndicator animates
      // indefinitely (there's no router in this isolated widget test to
      // ever navigate away), so pumpAndSettle would time out waiting for
      // animation that is never going to stop. A few discrete pumps is
      // enough to flush the mocked Future chain (check -> maybe purge ->
      // maybe a second AppStarted).
      await tester.pump();
      await tester.pump();
      await tester.pump();

      verify(() => purgeService.purge()).called(1);
      // Once from initState, once more after the purge completes.
      verify(() => authBloc.add(const AppStarted())).called(2);
    },
  );

  testWidgets(
    'a purge failure during the lease check renders an inline error instead '
    'of crashing',
    (tester) async {
      when(() => offlineLease.check(any()))
          .thenAnswer((_) async => LeaseStatus.expired);
      when(() => purgeService.purge())
          .thenThrow(const StorageException(code: 'PURGE_FAILED'));

      late BuildContext capturedContext;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BlocProvider<AuthBloc>.value(
            value: authBloc,
            child: Builder(
              builder: (context) {
                capturedContext = context;
                return SplashView(
                  offlineLease: offlineLease,
                  purgeService: purgeService,
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(capturedContext)!;

      expect(find.text(l10n.errorUnknown), findsOneWidget);
      // The failed purge means AppStarted is never re-dispatched a second
      // time -- only the unconditional initState() call fired.
      verify(() => authBloc.add(const AppStarted())).called(1);
    },
  );
}
