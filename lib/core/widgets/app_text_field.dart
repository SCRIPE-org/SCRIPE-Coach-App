// REDESIGN-PENDING
//
// Token-driven text input, plus two named-constructor variants
// (`.password`, `.otp`) that layer real behavior (visibility toggle, digit
// filtering) on top of the same token-driven decoration. [AppDropdown] lives
// in this file too -- it is the other half of "form field" widgets and
// shares the exact same decoration/border styling as [AppTextField].

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:scripe_coach/core/theme/scripe_tokens.dart';

class AppTextField extends StatefulWidget {
  const AppTextField({
    super.key,
    required this.label,
    this.errorText,
    this.obscure = false,
    this.keyboardType,
    this.controller,
  }) : _showObscureToggle = false,
       _inputFormatters = null,
       _textAlign = TextAlign.start;

  /// Password entry: starts obscured, with its own visibility toggle
  /// (unlike the base constructor's [obscure], which is a fixed, non-toggle
  /// state).
  const AppTextField.password({
    super.key,
    required this.label,
    this.errorText,
    this.controller,
  }) : obscure = true,
       keyboardType = TextInputType.visiblePassword,
       _showObscureToggle = true,
       _inputFormatters = null,
       _textAlign = TextAlign.start;

  /// OTP/verification-code entry: numeric keyboard, digits only, centered.
  AppTextField.otp({
    super.key,
    required this.label,
    this.errorText,
    this.controller,
    int length = 6,
  }) : obscure = false,
       keyboardType = TextInputType.number,
       _showObscureToggle = false,
       _inputFormatters = [
         FilteringTextInputFormatter.digitsOnly,
         LengthLimitingTextInputFormatter(length),
       ],
       _textAlign = TextAlign.center;

  final String label;
  final String? errorText;
  final bool obscure;
  final TextInputType? keyboardType;
  final TextEditingController? controller;

  final bool _showObscureToggle;
  final List<TextInputFormatter>? _inputFormatters;
  final TextAlign _textAlign;

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  late bool _obscured;

  @override
  void initState() {
    super.initState();
    _obscured = widget.obscure;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<ScripeTokens>()!;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(tokens.radiusM),
      borderSide: BorderSide(color: tokens.structural),
    );

    return TextField(
      controller: widget.controller,
      obscureText: _obscured,
      keyboardType: widget.keyboardType,
      textAlign: widget._textAlign,
      inputFormatters: widget._inputFormatters,
      decoration: InputDecoration(
        labelText: widget.label,
        errorText: widget.errorText,
        filled: true,
        fillColor: tokens.surfaceRaised,
        contentPadding: tokens.padM,
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: BorderSide(color: tokens.signal),
        ),
        errorBorder: border.copyWith(
          borderSide: BorderSide(color: tokens.danger),
        ),
        suffixIcon: widget._showObscureToggle
            ? IconButton(
                icon: Icon(_obscured ? Icons.visibility_off : Icons.visibility),
                color: tokens.neutral,
                onPressed: () => setState(() => _obscured = !_obscured),
              )
            : null,
      ),
    );
  }
}

/// Token-driven dropdown/select field -- same decoration language as
/// [AppTextField] so the two read as one family in a form.
class AppDropdown<T> extends StatelessWidget {
  const AppDropdown({
    super.key,
    required this.label,
    required this.items,
    required this.onChanged,
    this.value,
    this.errorText,
  });

  final String label;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;
  final T? value;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<ScripeTokens>()!;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(tokens.radiusM),
      borderSide: BorderSide(color: tokens.structural),
    );

    return DropdownButtonFormField<T>(
      initialValue: value,
      items: items,
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        errorText: errorText,
        filled: true,
        fillColor: tokens.surfaceRaised,
        contentPadding: tokens.padM,
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: BorderSide(color: tokens.signal),
        ),
        errorBorder: border.copyWith(
          borderSide: BorderSide(color: tokens.danger),
        ),
      ),
    );
  }
}
