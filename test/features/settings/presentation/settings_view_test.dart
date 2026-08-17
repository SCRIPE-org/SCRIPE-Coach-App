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
import 'package:scripe_coach/core/widgets/app_switch.dart';
import 'package:scripe_coach/features/settings/presentation/blocs/locale_bloc.dart';
import 'package:scripe_coach/features/settings/presentation/blocs/theme_bloc.dart';
import 'package:scripe_coach/features/settings/presentation/views/settings_view.dart';

class MockAuthBloc extends MockBloc<AuthEvent, AuthState> implements AuthBloc {}

class MockLocaleBloc extends MockBloc<LocaleEvent, LocaleState>
    implements LocaleBloc {}

class MockThemeBloc extends MockBloc<ThemeEvent, ThemeState>
    implements ThemeBloc {}

void main() {
  late MockAuthBloc authBloc;
  late MockLocaleBloc localeBloc;
  late MockThemeBloc themeBloc;

  // No `PackageInfo.setMockInitialValues` here any more: the About row's
  // version is injected through `SettingsView`'s constructor (resolved once
  // by the composition root) rather than read from the platform channel
  // inside `build`, so this screen no longer touches `package_info_plus` at
  // all.

  setUp(() {
    authBloc = MockAuthBloc();
    localeBloc = MockLocaleBloc();
    themeBloc = MockThemeBloc();
  });

  Future<AppLocalizations> pumpSettingsView(
    WidgetTester tester, {
    required Locale locale,
    required ThemeMode themeMode,
    String? appVersion = '1.0.0',
  }) async {
    whenListen(
      localeBloc,
      const Stream<LocaleState>.empty(),
      initialState: LocaleState(locale),
    );
    whenListen(
      themeBloc,
      const Stream<ThemeState>.empty(),
      initialState: ThemeState(themeMode),
    );

    late BuildContext capturedContext;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MultiBlocProvider(
          providers: [
            BlocProvider<AuthBloc>.value(value: authBloc),
            BlocProvider<LocaleBloc>.value(value: localeBloc),
            BlocProvider<ThemeBloc>.value(value: themeBloc),
          ],
          child: Builder(
            builder: (context) {
              capturedContext = context;
              return SettingsView(appVersion: appVersion);
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return AppLocalizations.of(capturedContext)!;
  }

  testWidgets(
    'the language switch reflects English as off and toggling it dispatches '
    "LocaleChanged(Locale('ar'))",
    (tester) async {
      await pumpSettingsView(
        tester,
        locale: const Locale('en'),
        themeMode: ThemeMode.system,
      );

      final appSwitch = tester.widget<AppSwitch>(find.byType(AppSwitch));
      expect(appSwitch.value, isFalse);

      await tester.tap(find.byType(Switch));
      await tester.pump();

      verify(() => localeBloc.add(const LocaleChanged(Locale('ar')))).called(1);
    },
  );

  testWidgets(
    'the language switch reflects Arabic as on and toggling it dispatches '
    "LocaleChanged(Locale('en'))",
    (tester) async {
      await pumpSettingsView(
        tester,
        locale: const Locale('ar'),
        themeMode: ThemeMode.system,
      );

      final appSwitch = tester.widget<AppSwitch>(find.byType(AppSwitch));
      expect(appSwitch.value, isTrue);

      await tester.tap(find.byType(Switch));
      await tester.pump();

      verify(() => localeBloc.add(const LocaleChanged(Locale('en')))).called(1);
    },
  );

  testWidgets(
    'selecting the dark theme segment dispatches ThemeModeChanged(dark)',
    (tester) async {
      final l10n = await pumpSettingsView(
        tester,
        locale: const Locale('en'),
        themeMode: ThemeMode.system,
      );

      await tester.tap(find.text(l10n.settingsThemeDark));
      await tester.pump();

      verify(() => themeBloc.add(const ThemeModeChanged(ThemeMode.dark)))
          .called(1);
    },
  );

  testWidgets('tapping the logout button dispatches LogoutRequested', (
    tester,
  ) async {
    final l10n = await pumpSettingsView(
      tester,
      locale: const Locale('en'),
      themeMode: ThemeMode.system,
    );

    await tester.tap(find.widgetWithText(ElevatedButton, l10n.logout));
    await tester.pump();

    verify(() => authBloc.add(const LogoutRequested())).called(1);
  });

  testWidgets('shows the injected app version in the about section', (
    tester,
  ) async {
    final l10n = await pumpSettingsView(
      tester,
      locale: const Locale('en'),
      themeMode: ThemeMode.system,
    );

    expect(find.text(l10n.settingsVersion('1.0.0')), findsOneWidget);
  });

  testWidgets(
    'renders the about row without a subtitle when the version is unknown',
    (tester) async {
      // The composition root swallows a failed `package_info_plus` read and
      // passes null rather than hard-stopping the app over a cosmetic
      // string -- this is what that degraded state looks like on screen.
      final l10n = await pumpSettingsView(
        tester,
        locale: const Locale('en'),
        themeMode: ThemeMode.system,
        appVersion: null,
      );

      expect(find.text(l10n.settingsAbout), findsOneWidget);
      expect(find.text(l10n.settingsVersion('1.0.0')), findsNothing);
    },
  );
}
