import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/core/auth/safe_bloc.dart';
import 'package:scripe_coach/core/storage/key_value_store.dart';

/// Persistence key for the selected [ThemeMode]'s name (`system`/`light`/
/// `dark`) in the injected [KeyValueStore].
const kThemeModePreferenceKey = 'theme_mode_preference';

/// Every intent [ThemeBloc] reacts to. Past-tense name per this app's Bloc
/// convention (design spec §11).
sealed class ThemeEvent extends Equatable {
  const ThemeEvent();

  @override
  List<Object?> get props => const [];
}

/// The user picked a different theme mode from the settings theme selector.
final class ThemeModeChanged extends ThemeEvent {
  const ThemeModeChanged(this.themeMode);

  final ThemeMode themeMode;

  @override
  List<Object?> get props => [themeMode];
}

/// [ThemeBloc]'s only state: the app's current theme mode.
final class ThemeState extends Equatable {
  const ThemeState(this.themeMode);

  final ThemeMode themeMode;

  @override
  List<Object?> get props => [themeMode];
}

/// Owns the app's selected [ThemeMode]: persists it to the injected
/// [KeyValueStore] so it survives a relaunch, and emits it as bloc state for
/// `ScripeCoachApp` (`MaterialApp.router.themeMode`) and `SettingsView`'s
/// theme selector to both read and drive.
///
/// Unlike [LocaleBloc], nothing outside the widget tree needs a live mirror
/// of the selected theme mode (there is no theme-mode analogue of
/// `AuthInterceptor`), so this bloc has no notifier-mirroring seam --
/// `ScripeCoachApp` reads it directly via `BlocBuilder`.
class ThemeBloc extends SafeBloc<ThemeEvent, ThemeState> {
  ThemeBloc({required this._store, ThemeMode initial = ThemeMode.system})
    : super(ThemeState(initial)) {
    on<ThemeModeChanged>(_onThemeModeChanged);
  }

  final KeyValueStore _store;

  Future<void> _onThemeModeChanged(
    ThemeModeChanged event,
    Emitter<ThemeState> emit,
  ) async {
    emit(ThemeState(event.themeMode));
    await _store.setString(kThemeModePreferenceKey, event.themeMode.name);
  }

  /// Reads whatever theme mode was persisted from an earlier session, or
  /// [fallback] if nothing has been saved yet (or the stored value is no
  /// longer a recognized [ThemeMode] name). Mirrors [LocaleBloc]
  /// .readPersisted]'s contract and reason for existing -- the composition
  /// root awaits this before constructing the bloc so the first frame
  /// already renders in the persisted theme.
  static Future<ThemeMode> readPersisted(
    KeyValueStore store, {
    ThemeMode fallback = ThemeMode.system,
  }) async {
    final name = await store.getString(kThemeModePreferenceKey);
    if (name == null) return fallback;
    return ThemeMode.values.firstWhere(
      (mode) => mode.name == name,
      orElse: () => fallback,
    );
  }
}
