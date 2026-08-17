// REDESIGN-PENDING
//
// Minimal placeholder body. Plain AppScaffold + library widgets only.

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/core/auth/auth_bloc.dart';
import 'package:scripe_coach/core/auth/auth_event.dart';
import 'package:scripe_coach/core/l10n/arb/app_localizations.dart';
import 'package:scripe_coach/core/theme/scripe_tokens.dart';
import 'package:scripe_coach/core/widgets/app_button.dart';
import 'package:scripe_coach/core/widgets/app_card.dart';
import 'package:scripe_coach/core/widgets/app_list_tile.dart';
import 'package:scripe_coach/core/widgets/app_scaffold.dart';
import 'package:scripe_coach/core/widgets/app_switch.dart';
import 'package:scripe_coach/features/settings/presentation/blocs/locale_bloc.dart';
import 'package:scripe_coach/features/settings/presentation/blocs/theme_bloc.dart';

/// The settings screen: language, theme, logout, and app version.
///
/// A pure function of [locale], [themeMode] and [appVersion] --
/// `SettingsView` (the file above this one) is the only thing that unwraps
/// `LocaleBloc`/`ThemeBloc` state; this widget just renders it and
/// dispatches events back.
class SettingsViewBody extends StatelessWidget {
  const SettingsViewBody({
    required this.locale,
    required this.themeMode,
    required this.appVersion,
    super.key,
  });

  final Locale locale;
  final ThemeMode themeMode;

  /// The `version` from `package_info_plus`, resolved **once** by the
  /// composition root and handed down, or `null` if that read failed.
  ///
  /// This used to be a `FutureBuilder(future: PackageInfo.fromPlatform())`
  /// built inline here, which was wrong twice over. Mechanically, a
  /// `future:` expression evaluated inside `build` is a *new* future on
  /// every rebuild, so the platform channel was re-invoked on every locale
  /// change, every theme change, and every parent rebuild -- and this
  /// screen rebuilds on exactly those. Architecturally, it was the only
  /// place in the app where Presentation reached straight into
  /// Infrastructure (design spec §4/§11: constructor injection everywhere
  /// outside `core/di/`). Both go away by resolving it where every other
  /// async startup read already happens.
  final String? appVersion;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).extension<ScripeTokens>()!;
    final isArabic = locale.languageCode == 'ar';

    return AppScaffold(
      title: l10n.settingsTitle,
      showBackButton: false,
      body: ListView(
        children: [
          AppCard(
            child: AppSwitch(
              value: isArabic,
              // Deliberately hardcoded, not an ARB key: these are the two
              // languages' own autonyms (each name written in its own
              // script), not text that should ever be translated -- a
              // language picker showing "English" translated to "الإنجليزية"
              // (or vice versa) would be strictly worse for a user trying to
              // find their language. `AppSwitch` itself already carries the
              // LTR-pinned house rule (only the switch control is wrapped in
              // `Directionality(ltr)`; the label stays in the ambient
              // direction), so this widget does not need to reimplement it.
              label: isArabic ? 'العربية' : 'English',
              onChanged: (selectArabic) => context.read<LocaleBloc>().add(
                LocaleChanged(Locale(selectArabic ? 'ar' : 'en')),
              ),
            ),
          ),
          SizedBox(height: tokens.padM.top),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.settingsTheme,
                  style: TextStyle(color: tokens.neutral),
                ),
                SizedBox(height: tokens.padS.top),
                SegmentedButton<ThemeMode>(
                  segments: [
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text(l10n.settingsThemeSystem),
                    ),
                    ButtonSegment(
                      value: ThemeMode.light,
                      label: Text(l10n.settingsThemeLight),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      label: Text(l10n.settingsThemeDark),
                    ),
                  ],
                  selected: {themeMode},
                  onSelectionChanged: (selection) => context
                      .read<ThemeBloc>()
                      .add(ThemeModeChanged(selection.first)),
                ),
              ],
            ),
          ),
          SizedBox(height: tokens.padL.top),
          AppButton(
            label: l10n.logout,
            variant: AppButtonVariant.destructive,
            onPressed: () =>
                context.read<AuthBloc>().add(const LogoutRequested()),
          ),
          SizedBox(height: tokens.padL.top),
          AppCard(
            child: AppListTile(
              title: l10n.settingsAbout,
              subtitle: appVersion == null
                  ? null
                  : l10n.settingsVersion(appVersion!),
            ),
          ),
        ],
      ),
    );
  }
}
