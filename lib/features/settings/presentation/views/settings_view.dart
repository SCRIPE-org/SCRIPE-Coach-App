// REDESIGN-PENDING
//
// View -> BlocConsumer wrapper -> body widget file convention (architecture
// design doc §"View constraints"): this file stays thin and only wires
// state to SettingsViewBody; all actual layout lives there. Two blocs, not
// one, back this screen (LocaleBloc for the language switch, ThemeBloc for
// the theme selector) -- nested `BlocBuilder`s combine them into the two
// plain values SettingsViewBody actually needs, which keeps that body a
// pure function of its parameters and testable without MockBloc plumbing
// for either one. AuthBloc is deliberately not read here: SettingsViewBody
// only ever *writes* to it (`LogoutRequested`), so there is nothing to
// watch or unwrap.

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/features/settings/presentation/blocs/locale_bloc.dart';
import 'package:scripe_coach/features/settings/presentation/blocs/theme_bloc.dart';
import 'package:scripe_coach/features/settings/presentation/views/widgets/settings_view_body.dart';

class SettingsView extends StatelessWidget {
  const SettingsView({this.appVersion, super.key});

  /// The app version string for the About row, resolved once by the
  /// composition root (`package_info_plus`) and threaded down through
  /// `appRouter`. `null` when that read failed, in which case the About row
  /// simply renders without a subtitle. See [SettingsViewBody.appVersion]
  /// for why this is injected rather than read here.
  final String? appVersion;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LocaleBloc, LocaleState>(
      builder: (context, localeState) => BlocBuilder<ThemeBloc, ThemeState>(
        builder: (context, themeState) => SettingsViewBody(
          locale: localeState.locale,
          themeMode: themeState.themeMode,
          appVersion: appVersion,
        ),
      ),
    );
  }
}
