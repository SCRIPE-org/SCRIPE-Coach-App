// REDESIGN-PENDING
//
// Minimal placeholder screen. View -> BlocConsumer wrapper -> body widget
// file convention (architecture design doc §"View constraints"): this file
// stays thin and only wires AuthBloc's state stream to LoginViewBody; all
// actual layout lives there.

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/core/auth/auth_bloc.dart';
import 'package:scripe_coach/core/auth/auth_state.dart';
import 'package:scripe_coach/features/auth/presentation/views/widgets/login_view_body.dart';

class LoginView extends StatelessWidget {
  const LoginView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<AuthBloc, AuthState>(
      // No side effect to run here yet -- navigation off this screen is
      // driven entirely by the router's single-authority redirect (Task
      // 19), not by this screen reacting to state changes itself. The
      // listener slot is kept (rather than using a plain BlocBuilder) so
      // this file matches the same view -> consumer -> body shape as every
      // other screen in this feature, per the house convention.
      listener: (context, state) {},
      builder: (context, state) => LoginViewBody(state: state),
    );
  }
}
