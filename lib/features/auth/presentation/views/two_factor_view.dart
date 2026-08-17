// REDESIGN-PENDING
//
// Minimal placeholder screen. View -> BlocConsumer wrapper -> body widget
// file convention, same shape as login_view.dart.

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/core/auth/auth_bloc.dart';
import 'package:scripe_coach/core/auth/auth_state.dart';
import 'package:scripe_coach/features/auth/presentation/views/widgets/two_factor_view_body.dart';

class TwoFactorView extends StatelessWidget {
  const TwoFactorView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<AuthBloc, AuthState>(
      listener: (context, state) {},
      builder: (context, state) => TwoFactorViewBody(state: state),
    );
  }
}
