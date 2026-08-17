import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';
import 'package:scripe_coach/core/theme/app_theme.dart';
import 'package:scripe_coach/core/widgets/app_banner.dart';

void main() {
  testWidgets(
    'AppBanner.offline renders the single shared localized offline string',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(body: AppBanner.offline(context)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)))!;
      expect(l10n.offlineBanner, isNotEmpty);
      expect(find.text(l10n.offlineBanner), findsOneWidget);
    },
  );

  testWidgets(
    'a manually built AppBanner shows its own message and dismiss control',
    (tester) async {
      var dismissed = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: AppBanner(
              message: 'Sync failed',
              onDismiss: () => dismissed = true,
            ),
          ),
        ),
      );

      expect(find.text('Sync failed'), findsOneWidget);
      await tester.tap(find.byType(IconButton));
      expect(dismissed, isTrue);
    },
  );
}
