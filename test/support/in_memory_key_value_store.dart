import 'package:scripe_coach/core/storage/key_value_store.dart';

/// A plain in-memory [KeyValueStore] for tests -- no platform channel, no
/// `SharedPreferencesAsync.setMockInitialValues` plumbing, and (unlike a
/// `mocktail` mock) genuinely round-trips a `setString` into the next
/// `getString`, which is exactly what `LocaleBloc`/`ThemeBloc` persistence
/// tests need to assert on.
class InMemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> getString(String key) async => _values[key];

  @override
  Future<void> setString(String key, String value) async {
    _values[key] = value;
  }
}
