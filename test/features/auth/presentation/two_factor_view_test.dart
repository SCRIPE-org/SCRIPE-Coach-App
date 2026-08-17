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
import 'package:scripe_coach/features/auth/presentation/views/two_factor_view.dart';

class MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

void main() {
  late MockAuthBloc authBloc;

  setUp(() {
    authBloc = MockAuthBloc();
  });

  Future<AppLocalizations> pumpTwoFactorView(WidgetTester tester) async {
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
              return const TwoFactorView();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return AppLocalizations.of(capturedContext)!;
  }

  testWidgets(
    'entering a code and submitting adds TwoFactorSubmitted with that code, '
    'without re-collecting username/password',
    (tester) async {
      whenListen(
        authBloc,
        const Stream<AuthState>.empty(),
        initialState: const Requires2FA(
          username: 'coach1',
          password: 'hunter2',
        ),
      );

      await pumpTwoFactorView(tester);

      await tester.enterText(find.byType(TextField), '654321');
      await tester.tap(find.byType(ElevatedButton));
      await tester.pump();

      verify(() => authBloc.add(const TwoFactorSubmitted(code: '654321')))
          .called(1);
      // The form never had a username/password field to begin with -- there
      // is exactly one input on this screen.
      expect(find.byType(TextField), findsOneWidget);
    },
  );

  testWidgets(
    'a failed attempt (2FA_INVALID_CODE) stays on this screen with the '
    'localized error shown, and the retry control is still present',
    (tester) async {
      whenListen(
        authBloc,
        const Stream<AuthState>.empty(),
        initialState: const Requires2FA(
          username: 'coach1',
          password: 'hunter2',
          error: ValidationException(fieldErrors: {}, code: '2FA_INVALID_CODE'),
        ),
      );

      final l10n = await pumpTwoFactorView(tester);

      expect(find.text(l10n.errorTwoFactorInvalidCode), findsOneWidget);
      expect(find.text('2FA_INVALID_CODE'), findsNothing);
      // The code field and submit button are still there -- retry without
      // navigating away or re-entering credentials.
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byType(ElevatedButton), findsOneWidget);
    },
  );
}
