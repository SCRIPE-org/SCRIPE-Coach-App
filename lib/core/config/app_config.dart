/// Immutable per-flavor runtime configuration, populated at build time via
/// `--dart-define-from-file=env/<flavor>.json`. Values here are never
/// secret — the app ships zero secrets by design.
class AppConfig {
  const AppConfig({required this.apiBaseUrl, required this.flavor});

  factory AppConfig.fromEnvironment() => const AppConfig(
        apiBaseUrl: String.fromEnvironment('API_BASE_URL'),
        flavor: String.fromEnvironment('FLAVOR', defaultValue: 'dev'),
      );

  final String apiBaseUrl;
  final String flavor;

  bool get isProd => flavor == 'prod';
}
