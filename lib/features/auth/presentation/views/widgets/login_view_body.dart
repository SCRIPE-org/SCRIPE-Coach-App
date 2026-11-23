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

/// The login form: `username` + password, per the real backend contract
/// (design spec §7.2) -- the wire field, `LoginSubmitted`'s field, and this
/// form's field are all literally `username` (it accepts a username or an
/// email value server-side, but the field itself is never called `email`).
///
/// The only error this form ever renders is a single, whole-form message
/// from [AuthState.Unauthenticated.error] -- a 401 with an `errorCode`
/// (`AUTH_INVALID_CREDENTIALS` / `AUTH_ACCOUNT_LOCKED` /
/// `AUTH_ACCOUNT_DEACTIVATED`). There is deliberately no per-field (422
/// `ValidationException.fieldErrors`) rendering here: that is not the shape
/// a real login failure arrives in.
class LoginViewBody extends StatefulWidget {
  const LoginViewBody({required this.state, super.key});

  final AuthState state;

  @override
  State<LoginViewBody> createState() => _LoginViewBodyState();
}

class _LoginViewBodyState extends State<LoginViewBody> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _submit() {
    context.read<AuthBloc>().add(
      LoginSubmitted(
        username: _usernameController.text,
        password: _passwordController.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).extension<ScripeTokens>()!;
    final state = widget.state;
    final error = state is Unauthenticated ? state.error : null;
    final quarantinedCount = state is Unauthenticated
        ? state.quarantinedCount
        : 0;
    final isSubmitting = state is Authenticating;

    return AppScaffold(
      title: l10n.loginTitle,
      showBackButton: false,
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (quarantinedCount > 0) ...[
              AppBanner(
                message: l10n.loginQuarantinedNotice(quarantinedCount),
                icon: Icons.inventory_2_outlined,
                variant: AppBannerVariant.warning,
              ),
              SizedBox(height: tokens.padM.top),
            ],
            if (error != null) ...[
              AppBanner(
                message: authErrorMessage(l10n, error),
                icon: Icons.error_outline,
                variant: AppBannerVariant.danger,
              ),
              SizedBox(height: tokens.padM.top),
            ],
            AppTextField(
              label: l10n.loginUsernameLabel,
              controller: _usernameController,
              keyboardType: TextInputType.text,
              // A username is an identifier, not prose: autocorrecting it
              // silently breaks logins, and leaving suggestions on lets the
              // OS keyboard add it to its learned-words dictionary -- a
              // device-wide store that outlives this app and offers the
              // coach's username as a suggestion in every other app on the
              // phone.
              autocorrect: false,
              enableSuggestions: false,
            ),
            SizedBox(height: tokens.padM.top),
            AppTextField.password(
              label: l10n.loginPasswordLabel,
              controller: _passwordController,
            ),
            SizedBox(height: tokens.padL.top),
            AppButton(
              label: l10n.loginSubmit,
              onPressed: isSubmitting ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}
