import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/theme/app_theme.dart';
import 'package:scripe_coach/core/widgets/app_switch.dart';

void main() {
  group('AppSwitch LTR-pinning (standing product rule)', () {
    // Standing rule: switches/toggles never mirror under RTL -- "ON" is
    // physically on the right in Arabic too. The fix must be scoped to the
    // Switch control itself (`Directionality(ltr)` wrapping ONLY the Switch),
    // never a layout wrapper around the whole row (which would also drag the
    // label's reading order along with it). This test proves the *scoping*,
    // not just that the widget renders: it inspects the actual nearest
    // Directionality ancestor of the Switch element versus the label
    // element while a real RTL ambient direction is active.
    testWidgets(
      'the Switch control stays LTR while the ambient label stays RTL',
      (tester) async {
        const label = 'الإشعارات'; // Arabic for "Notifications".

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: Directionality(
                textDirection: TextDirection.rtl,
                child: AppSwitch(value: true, onChanged: (_) {}, label: label),
              ),
            ),
          ),
        );

        final switchElement = tester.element(find.byType(Switch));
        final labelElement = tester.element(find.text(label));

        // Directionality.of() resolves the *nearest* enclosing Directionality
        // -- exactly the ancestor Flutter itself uses to decide the Switch's
        // internal thumb-slide direction. If AppSwitch ever regresses to
        // wrapping a whole Row (or drops the inner Directionality entirely),
        // this resolves to rtl and the test fails.
        expect(
          Directionality.of(switchElement),
          TextDirection.ltr,
          reason: 'the physical Switch must never mirror in RTL layouts',
        );

        // The label must remain in the ambient RTL direction -- proving the
        // override is scoped to the Switch only, not the whole subtree.
        expect(
          Directionality.of(labelElement),
          TextDirection.rtl,
          reason: 'only the Switch is LTR-pinned; the label stays in ambient direction',
        );
      },
    );

    testWidgets(
      'the ambient direction is LTR when no RTL wrapper is present (control case)',
      (tester) async {
        const label = 'Notifications';

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: AppSwitch(value: false, onChanged: (_) {}, label: label),
            ),
          ),
        );

        final switchElement = tester.element(find.byType(Switch));
        expect(Directionality.of(switchElement), TextDirection.ltr);
      },
    );

    testWidgets('tapping the switch invokes onChanged with the toggled value', (
      tester,
    ) async {
      bool? newValue;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: AppSwitch(
              value: false,
              onChanged: (value) => newValue = value,
              label: 'Notifications',
            ),
          ),
        ),
      );

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(newValue, isTrue);
    });
  });
}
