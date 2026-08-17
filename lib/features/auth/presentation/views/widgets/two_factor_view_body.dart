// REDESIGN-PENDING
//
// Minimal placeholder body. Plain AppScaffold + library widgets only.

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/core/auth/auth_bloc.dart';
import 'package:scripe_coach/core/auth/auth_event.dart';
import 'package:scripe_coach/core/auth/auth_state.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';
import 'package:scripe_coach/core/theme/scripe_tokens.dart';
import 'package:scripe_coach/core/widgets/app_banner.dart';
import 'package:scripe_coach/core/widgets/app_button.dart';
import 'package:scripe_coach/core/widgets/app_scaffold.dart';
import 'package:scripe_coach/core/widgets/app_text_field.dart';
import 'package:scripe_coach/features/auth/presentation/auth_error_messages.dart';

/// The 2FA code form. [TwoFactorSubmitted] carries only the entered [code]
/// -- `AuthBloc` reads the username/password that got the user here back off
/// the current [Requires2FA] state (see that state's doc comment), so this
/// screen never needs to hold or re-collect credentials. A failed attempt
/// (`2FA_INVALID_CODE` / `2FA_CODE_ALREADY_USED` / `2FA_NOT_ENABLED`) stays
/// on [Requires2FA] with `error` attached (Task 14) -- the user can retype
/// the code and resubmit without ever leaving this screen.
class TwoFactorViewBody extends StatefulWidget {
  const TwoFactorViewBody({required this.state, super.key});

  final AuthState state;

  @override
  State<TwoFactorViewBody> createState() => _TwoFactorViewBodyState();
}

class _TwoFactorViewBodyState extends State<TwoFactorViewBody> {
  final _codeController = TextEditingController();

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  void _submit() {
    context.read<AuthBloc>().add(
      TwoFactorSubmitted(code: _codeController.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).extension<ScripeTokens>()!;
    final state = widget.state;
    final error = state is Requires2FA ? state.error : null;
    final isSubmitting = state is Authenticating;

    return AppScaffold(
      title: l10n.twoFactorTitle,
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error != null) ...[
              AppBanner(
                message: authErrorMessage(l10n, error),
                icon: Icons.error_outline,
                variant: AppBannerVariant.danger,
              ),
              SizedBox(height: tokens.padM.top),
            ],
            AppTextField.otp(
              label: l10n.twoFactorCodeLabel,
              controller: _codeController,
            ),
            SizedBox(height: tokens.padL.top),
            AppButton(
              label: l10n.twoFactorSubmit,
              onPressed: isSubmitting ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}
