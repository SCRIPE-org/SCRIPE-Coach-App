import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';

void main() {
  testWidgets(
    'AppLocalizations resolves the Arabic dual (two) plural form for playersCount',
    (tester) async {
      late BuildContext capturedContext;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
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

      final l10n = AppLocalizations.of(capturedContext);
      expect(l10n, isNotNull);
      expect(l10n!.playersCount(2), 'لاعبان');
    },
  );
}
