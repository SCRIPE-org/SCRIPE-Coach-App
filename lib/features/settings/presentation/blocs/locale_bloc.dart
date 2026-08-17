import 'dart:ui' show Locale;

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/core/auth/safe_bloc.dart';
import 'package:scripe_coach/core/storage/key_value_store.dart';

/// Persistence key for the selected locale's language code (`en`/`ar`) in
/// the injected [KeyValueStore].
const kLocalePreferenceKey = 'locale_language_code';

/// Every intent [LocaleBloc] reacts to. Past-tense name per this app's Bloc
/// convention (design spec §11).
sealed class LocaleEvent extends Equatable {
  const LocaleEvent();

  @override
  List<Object?> get props => const [];
}

/// The user picked a different locale, e.g. from the settings language
/// switch.
final class LocaleChanged extends LocaleEvent {
  const LocaleChanged(this.locale);

  final Locale locale;

  @override
  List<Object?> get props => [locale];
}

/// [LocaleBloc]'s only state: the app's current locale.
final class LocaleState extends Equatable {
  const LocaleState(this.locale);

  final Locale locale;

  @override
  List<Object?> get props => [locale];
}

/// Owns the app's selected locale: persists it to the injected
/// [KeyValueStore] so it survives a relaunch, and emits it as bloc state for
/// `SettingsView`'s language switch to read and drive.
///
/// ## The optional [localeNotifier] parameter
///
/// `ScripeCoachApp`'s `locale` constructor parameter is a
/// `ValueListenable<Locale>` -- deliberately, per that class's own doc
/// comment (Task 20's forward note): it is driven by a plain
/// `ValueNotifier<Locale>` that `AuthInterceptor` *also* reads
/// synchronously on every request (`localeTag: () =>
/// locale.value.languageCode`), entirely outside the widget tree, where a
/// `BuildContext`-scoped bloc listener cannot reach. Rather than restructure
/// either of those two existing consumers, this bloc optionally mirrors its
/// own state into that same notifier on every change -- [KeyValueStore]
/// handles durable persistence across relaunches; this handles the live,
/// same-session mirror those two non-bloc-aware consumers need. Wired by
/// the composition root (`configureDependencies`), which owns both this
/// bloc and the notifier.
///
/// `null` is the correct value everywhere else -- a widget test asserting
/// on [state] (or `SettingsView`'s own tests) should not have to construct
/// a throwaway notifier just to satisfy this constructor.
class LocaleBloc extends SafeBloc<LocaleEvent, LocaleState> {
  LocaleBloc({
    required this._store,
    Locale initial = const Locale('en'),
    this._localeNotifier,
  }) : super(LocaleState(initial)) {
    on<LocaleChanged>(_onLocaleChanged);
  }

  final KeyValueStore _store;
  final ValueNotifier<Locale>? _localeNotifier;

  Future<void> _onLocaleChanged(
    LocaleChanged event,
    Emitter<LocaleState> emit,
  ) async {
    emit(LocaleState(event.locale));
    _localeNotifier?.value = event.locale;
    await _store.setString(kLocalePreferenceKey, event.locale.languageCode);
  }

  /// Reads whatever locale was persisted from an earlier session (via
  /// [LocaleChanged]'s handler), or [fallback] if nothing has been saved
  /// yet.
  ///
  /// The composition root awaits this *before* constructing the bloc
  /// (mirrors `ConnectivityBloc`'s composition-root-supplied `initial:`
  /// pattern in `injection.dart`) so the very first frame already renders
  /// in the persisted locale instead of flashing English first.
  static Future<Locale> readPersisted(
    KeyValueStore store, {
    Locale fallback = const Locale('en'),
  }) async {
    final code = await store.getString(kLocalePreferenceKey);
    return code == null ? fallback : Locale(code);
  }
}
