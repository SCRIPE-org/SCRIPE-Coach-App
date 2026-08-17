import 'package:shared_preferences/shared_preferences.dart';

/// A minimal string-keyed persistence abstraction.
///
/// Exists so blocs that need durable preferences (`LocaleBloc`, `ThemeBloc`)
/// depend on this narrow interface instead of `shared_preferences` directly
/// -- which keeps their unit tests free of a platform-channel plugin. Tests
/// hand them a plain in-memory implementation instead (see
/// `test/support/in_memory_key_value_store.dart`); production hands them
/// [SharedPreferencesKeyValueStore].
///
/// Deliberately just two methods. Nothing in this app persists anything
/// other than simple string preferences yet -- add a method here only when
/// a real caller needs one, not speculatively.
abstract interface class KeyValueStore {
  Future<String?> getString(String key);

  Future<void> setString(String key, String value);
}

/// Production [KeyValueStore], backed by [SharedPreferencesAsync].
///
/// Deliberately the async, no-cache-warmup API -- not the legacy
/// `SharedPreferences.getInstance()` singleton -- per the package's current
/// guidance. Nothing in this app needs a synchronous read of a preference
/// (both callers already await a `KeyValueStore` result during composition
/// -- see `configureDependencies`'s locale/theme startup reads), so there is
/// no reason to pay for the legacy API's eager full-prefs cache.
class SharedPreferencesKeyValueStore implements KeyValueStore {
  SharedPreferencesKeyValueStore([SharedPreferencesAsync? preferences])
    : _preferences = preferences ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _preferences;

  @override
  Future<String?> getString(String key) => _preferences.getString(key);

  @override
  Future<void> setString(String key, String value) =>
      _preferences.setString(key, value);
}
