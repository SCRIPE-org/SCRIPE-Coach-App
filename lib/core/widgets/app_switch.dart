// REDESIGN-PENDING
//
// Token-driven on/off switch with a trailing label.

import 'package:flutter/material.dart';

import 'package:scripe_coach/core/theme/scripe_tokens.dart';

/// Token-driven switch.
///
/// **LTR-pinned rule (standing product rule, not a suggestion):** the
/// physical switch control never mirrors under RTL layouts -- "ON" stays
/// physically on the right even when the app is in Arabic. This is achieved
/// by wrapping ONLY the [Switch] widget itself in
/// `Directionality(textDirection: TextDirection.ltr)` -- never by forcing
/// direction on a layout wrapper (e.g. the surrounding [Row]), which would
/// also drag the label's reading order and the row's child ordering along
/// with it. [label] is intentionally left in the ambient (possibly RTL)
/// direction; only the switch control is pinned.
class AppSwitch extends StatelessWidget {
  const AppSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<ScripeTokens>()!;

    return Row(
      children: [
        Expanded(
          child: Text(label, style: TextStyle(color: tokens.neutral)),
        ),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: tokens.signal,
          ),
        ),
      ],
    );
  }
}
