import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/app/bootstrap_error_view.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';

void main() {
  testWidgets(
    'renders a legible error message instead of a blank/crashed screen',
    (tester) async {
      await tester.pumpWidget(const BootstrapErrorView());
      await tester.pumpAndSettle();

      late BuildContext capturedContext;
      // Re-pump with a Builder to fetch the exact localized string this
      // widget itself renders, rather than hardcoding the English text
      // separately (which would drift silently if the ARB value changes).
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              capturedContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(capturedContext)!;

      await tester.pumpWidget(const BootstrapErrorView());
      await tester.pumpAndSettle();

      expect(find.text(l10n.errorUnknown), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
    },
  );

  testWidgets('builds without any DI/service-locator dependency', (
    tester,
  ) async {
    // The whole point of this widget: it must be constructible even when
    // `configureDependencies` never ran (that's precisely when it's shown).
    // Simply pumping it with no DI setup anywhere in this test file is the
    // proof.
    await expectLater(
      () => tester.pumpWidget(const BootstrapErrorView()),
      returnsNormally,
    );
  });
}
