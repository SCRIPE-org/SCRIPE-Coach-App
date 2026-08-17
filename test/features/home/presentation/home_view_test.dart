import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';
import 'package:scripe_coach/core/sync/connectivity_bloc.dart';
import 'package:scripe_coach/core/theme/app_theme.dart';
import 'package:scripe_coach/features/home/presentation/views/home_view.dart';

class MockConnectivityBloc
    extends MockBloc<ConnectivityChanged, ConnectivityState>
    implements ConnectivityBloc {}

void main() {
  late MockConnectivityBloc connectivityBloc;

  setUp(() {
    connectivityBloc = MockConnectivityBloc();
  });

  Future<AppLocalizations> pumpHomeView(WidgetTester tester) async {
    late BuildContext capturedContext;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<ConnectivityBloc>.value(
          value: connectivityBloc,
          child: Builder(
            builder: (context) {
              capturedContext = context;
              return const HomeView();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return AppLocalizations.of(capturedContext)!;
  }

  testWidgets(
    'renders the offline banner while ConnectivityBloc reports Offline',
    (tester) async {
      whenListen(
        connectivityBloc,
        const Stream<ConnectivityState>.empty(),
        initialState: const Offline(),
      );

      final l10n = await pumpHomeView(tester);

      expect(find.text(l10n.offlineBanner), findsOneWidget);
      expect(find.text(l10n.homeSyncStatusStub), findsOneWidget);
    },
  );

  testWidgets(
    'does not render the offline banner while ConnectivityBloc reports Online',
    (tester) async {
      whenListen(
        connectivityBloc,
        const Stream<ConnectivityState>.empty(),
        initialState: const Online(),
      );

      final l10n = await pumpHomeView(tester);

      expect(find.text(l10n.offlineBanner), findsNothing);
      expect(find.text(l10n.homeSyncStatusStub), findsOneWidget);
    },
  );
}
