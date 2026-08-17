import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/theme/app_theme.dart';
import 'package:scripe_coach/core/theme/scripe_tokens.dart';
import 'package:scripe_coach/core/widgets/app_button.dart';

void main() {
  group('AppButton', () {
    testWidgets(
      'primary variant renders Ink foreground on a Signal Lime background (Lime house rule)',
      (tester) async {
        final theme = AppTheme.dark();
        final tokens = theme.extension<ScripeTokens>()!;

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: AppButton(label: 'Continue', onPressed: () {}),
            ),
          ),
        );

        final elevatedButton = tester.widget<ElevatedButton>(
          find.byType(ElevatedButton),
        );
        final style = elevatedButton.style;
        expect(style, isNotNull);

        expect(
          style!.backgroundColor?.resolve(<WidgetState>{}),
          tokens.signal,
          reason: 'primary AppButton fill must come from ScripeTokens.signal, never a raw color',
        );
        expect(
          style.foregroundColor?.resolve(<WidgetState>{}),
          tokens.ink,
          reason: 'text on a Signal Lime fill must always be Ink per the house rule -- never white',
        );
        // Same rule must hold in the light theme too -- the Lime rule is not
        // brightness-dependent.
        final lightTokens = AppTheme.light().extension<ScripeTokens>()!;
        expect(lightTokens.ink, tokens.ink);
      },
    );

    testWidgets('tapping an enabled button invokes onPressed exactly once', (
      tester,
    ) async {
      var tapCount = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: AppButton(label: 'Continue', onPressed: () => tapCount++),
          ),
        ),
      );

      await tester.tap(find.byType(ElevatedButton));
      await tester.pump();

      expect(tapCount, 1);
    });

    testWidgets('a null onPressed renders a disabled button', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(
            body: AppButton(label: 'Continue', onPressed: null),
          ),
        ),
      );

      final elevatedButton = tester.widget<ElevatedButton>(
        find.byType(ElevatedButton),
      );
      expect(elevatedButton.enabled, isFalse);
    });

    testWidgets(
      'destructive variant fills with ScripeTokens.danger, never the Lime signal',
      (tester) async {
        final theme = AppTheme.dark();
        final tokens = theme.extension<ScripeTokens>()!;

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: AppButton(
                label: 'Delete account',
                onPressed: () {},
                variant: AppButtonVariant.destructive,
              ),
            ),
          ),
        );

        final elevatedButton = tester.widget<ElevatedButton>(
          find.byType(ElevatedButton),
        );
        final backgroundColor = elevatedButton.style?.backgroundColor?.resolve(
          <WidgetState>{},
        );
        expect(backgroundColor, tokens.danger);
        expect(backgroundColor, isNot(tokens.signal));
      },
    );

    testWidgets('secondary variant does not fill with the Lime signal color', (
      tester,
    ) async {
      final theme = AppTheme.dark();
      final tokens = theme.extension<ScripeTokens>()!;

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: AppButton(
              label: 'Cancel',
              onPressed: () {},
              variant: AppButtonVariant.secondary,
            ),
          ),
        ),
      );

      // Secondary is an outlined button, not the primary ElevatedButton.
      expect(find.byType(OutlinedButton), findsOneWidget);
      final outlinedButton = tester.widget<OutlinedButton>(
        find.byType(OutlinedButton),
      );
      final backgroundColor = outlinedButton.style?.backgroundColor?.resolve(
        <WidgetState>{},
      );
      expect(backgroundColor, isNot(tokens.signal));
    });
  });
}
