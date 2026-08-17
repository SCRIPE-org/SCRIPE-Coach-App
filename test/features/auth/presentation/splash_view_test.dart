import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scripe_coach/core/auth/auth_bloc.dart';
import 'package:scripe_coach/core/auth/auth_event.dart';
import 'package:scripe_coach/core/auth/auth_state.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';
import 'package:scripe_coach/core/theme/app_theme.dart';
import 'package:scripe_coach/features/auth/presentation/views/splash_view.dart';

class MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

void main() {
  late MockAuthBloc authBloc;

  setUp(() {
    authBloc = MockAuthBloc();
    whenListen(
      authBloc,
      const Stream<AuthState>.empty(),
      initialState: const AuthUnknown(),
    );
  });

  // The offline-lease-expiry check (and the race it used to have with the
  // router) now lives entirely inside AuthBloc._onAppStarted -- see that
  // handler's doc comment and test/core/auth/auth_bloc_test.dart's
  // "AppStarted" group, specifically the "NEVER emits Authenticated even
  // transiently" case, which is what actually proves the race is closed.
  // This screen's own job shrank to exactly one thing: dispatch AppStarted
  // on mount.
  testWidgets('dispatches AppStarted exactly once on mount', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<AuthBloc>.value(
          value: authBloc,
          child: const SplashView(),
        ),
      ),
    );
    await tester.pump();

    verify(() => authBloc.add(const AppStarted())).called(1);
  });
}
