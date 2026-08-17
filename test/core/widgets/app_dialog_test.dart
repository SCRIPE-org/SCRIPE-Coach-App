import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/theme/app_theme.dart';
import 'package:scripe_coach/core/widgets/app_dialog.dart';

void main() {
  Widget harness(Future<void> Function(BuildContext) onOpen) {
    return MaterialApp(
      theme: AppTheme.dark(),
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => onOpen(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
  }

  group('AppDialog.confirm', () {
    testWidgets('resolves true when the confirm action is tapped', (
      tester,
    ) async {
      bool? result;
      await tester.pumpWidget(
        harness((context) async {
          result = await AppDialog.confirm(
            context,
            title: 'Log out?',
            message: 'You will need to sign in again.',
            confirmLabel: 'Log out',
            cancelLabel: 'Cancel',
          );
        }),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();

      expect(result, isTrue);
    });

    testWidgets('resolves false when the cancel action is tapped', (
      tester,
    ) async {
      bool? result;
      await tester.pumpWidget(
        harness((context) async {
          result = await AppDialog.confirm(
            context,
            title: 'Log out?',
            message: 'You will need to sign in again.',
            confirmLabel: 'Log out',
            cancelLabel: 'Cancel',
          );
        }),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(result, isFalse);
    });

    testWidgets('resolves null when dismissed via barrier tap', (tester) async {
      bool? result = false;
      await tester.pumpWidget(
        harness((context) async {
          result = await AppDialog.confirm(
            context,
            title: 'Log out?',
            message: 'You will need to sign in again.',
            confirmLabel: 'Log out',
            cancelLabel: 'Cancel',
          );
        }),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Tap outside the dialog content to dismiss via the modal barrier.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(result, isNull);
    });
  });
}
