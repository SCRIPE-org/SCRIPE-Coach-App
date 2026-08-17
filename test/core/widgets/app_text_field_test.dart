import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/theme/app_theme.dart';
import 'package:scripe_coach/core/widgets/app_text_field.dart';

void main() {
  group('AppTextField', () {
    testWidgets('base constructor with obscure:true has no visibility toggle', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(
            body: AppTextField(label: 'Secret', obscure: true),
          ),
        ),
      );

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.obscureText, isTrue);
      expect(find.byType(IconButton), findsNothing);
    });

    testWidgets('errorText is surfaced on the field decoration', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(
            body: AppTextField(label: 'Email', errorText: 'Invalid email'),
          ),
        ),
      );

      expect(find.text('Invalid email'), findsOneWidget);
    });

    testWidgets(
      '.password starts obscured and its own toggle button flips visibility',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(body: AppTextField.password(label: 'Password')),
          ),
        );

        expect(
          tester.widget<TextField>(find.byType(TextField)).obscureText,
          isTrue,
        );
        expect(find.byType(IconButton), findsOneWidget);

        await tester.tap(find.byType(IconButton));
        await tester.pump();

        expect(
          tester.widget<TextField>(find.byType(TextField)).obscureText,
          isFalse,
        );

        // Tapping again flips it back.
        await tester.tap(find.byType(IconButton));
        await tester.pump();
        expect(
          tester.widget<TextField>(find.byType(TextField)).obscureText,
          isTrue,
        );
      },
    );

    testWidgets('.otp uses a numeric keyboard and filters non-digit input', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(body: AppTextField.otp(label: 'Code', length: 6)),
        ),
      );

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.keyboardType, TextInputType.number);
      expect(
        field.inputFormatters?.whereType<FilteringTextInputFormatter>(),
        isNotEmpty,
        reason: 'OTP entry must reject non-digit characters',
      );

      await tester.enterText(find.byType(TextField), 'a1b2c3');
      await tester.pump();

      expect(find.text('123'), findsOneWidget);
    });
  });
}
