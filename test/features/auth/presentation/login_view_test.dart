import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scripe_coach/core/auth/auth_bloc.dart';
import 'package:scripe_coach/core/auth/auth_event.dart';
import 'package:scripe_coach/core/auth/auth_state.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';
import 'package:scripe_coach/core/theme/app_theme.dart';
import 'package:scripe_coach/features/auth/presentation/views/login_view.dart';

class MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

void main() {
  late MockAuthBloc authBloc;

  setUp(() {
    authBloc = MockAuthBloc();
  });

  Future<void> pumpLoginView(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<AuthBloc>.value(
          value: authBloc,
          child: const LoginView(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'entering username and password and tapping submit adds LoginSubmitted with those exact values',
    (tester) async {
      whenListen(
        authBloc,
        const Stream<AuthState>.empty(),
        initialState: const Unauthenticated(),
      );

      await pumpLoginView(tester);

      final textFields = find.byType(TextField);
      expect(
        textFields,
        findsNWidgets(2),
        reason: 'the login form has exactly two fields: username, password',
      );
      await tester.enterText(textFields.at(0), 'coach1');
      await tester.enterText(textFields.at(1), 'hunter2');

      await tester.tap(find.byType(ElevatedButton));
      await tester.pump();

      verify(
        () => authBloc.add(
          const LoginSubmitted(username: 'coach1', password: 'hunter2'),
        ),
      ).called(1);
    },
  );

  testWidgets('a seeded AUTH_INVALID_CREDENTIALS error renders the localized message inline, '
      'not the raw backend code or a raw backend string', (tester) async {
    whenListen(
      authBloc,
      const Stream<AuthState>.empty(),
      initialState: const Unauthenticated(
        error: UnauthorizedException(code: 'AUTH_INVALID_CREDENTIALS'),
      ),
    );

    await pumpLoginView(tester);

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
              return const LoginView();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(capturedContext)!;

    expect(find.text(l10n.errorAuthInvalidCredentials), findsOneWidget);
    expect(find.text('AUTH_INVALID_CREDENTIALS'), findsNothing);
  });

  testWidgets(
    'renders quarantine reassurance banner when quarantinedCount > 0',
    (tester) async {
      whenListen(
        authBloc,
        const Stream<AuthState>.empty(),
        initialState: const Unauthenticated(
          error: UnauthorizedException(code: 'SESSION_REVOKED'),
          quarantinedCount: 2,
        ),
      );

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
                return const LoginView();
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(capturedContext)!;

      expect(find.text(l10n.loginQuarantinedNotice(2)), findsOneWidget);
      expect(find.text(l10n.errorSessionRevoked), findsOneWidget);
    },
  );
}
