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
import 'package:scripe_coach/features/auth/presentation/views/locked_view.dart';

class MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

void main() {
  late MockAuthBloc authBloc;

  setUp(() {
    authBloc = MockAuthBloc();
    whenListen(
      authBloc,
      const Stream<AuthState>.empty(),
      initialState: const Authenticated(),
    );
  });

  testWidgets(
    'tapping the re-auth button dispatches LogoutRequested -- the only '
    'backend-supported way off this locally-driven lock screen',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BlocProvider<AuthBloc>.value(
            value: authBloc,
            child: const LockedView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(ElevatedButton));
      await tester.pump();

      verify(() => authBloc.add(const LogoutRequested())).called(1);
    },
  );
}
