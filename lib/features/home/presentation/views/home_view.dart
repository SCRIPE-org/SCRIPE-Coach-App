// REDESIGN-PENDING
//
// View -> BlocConsumer wrapper -> body widget file convention (architecture
// design doc §"View constraints"): this file stays thin and only wires
// ConnectivityBloc's state stream to HomeViewBody; all actual layout lives
// there. ConnectivityBloc, not AuthBloc, is the state this screen's shell
// concern (the offline banner) actually depends on -- there is no side
// effect to run on a transition, so, per the same house convention
// `LoginView` documents, the `listener` slot is kept empty rather than
// switching to a plain `BlocBuilder`.

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/core/sync/connectivity_bloc.dart';
import 'package:scripe_coach/features/home/presentation/views/widgets/home_view_body.dart';

class HomeView extends StatelessWidget {
  const HomeView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<ConnectivityBloc, ConnectivityState>(
      listener: (context, state) {},
      builder: (context, state) => HomeViewBody(connectivityState: state),
    );
  }
}
