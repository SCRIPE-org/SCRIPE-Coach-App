import 'package:flutter/services.dart' show appFlavor;

/// Immutable per-flavor runtime configuration, populated at build time via
/// `--dart-define-from-file=env/<flavor>.json`. Values here are never
/// secret -- the app ships zero secrets by design (design spec §3).
///
/// ## Misconfiguration fails closed, not open
///
/// `String.fromEnvironment` has no notion of "missing": an absent
/// `--dart-define` is indistinguishable from one defined as the empty
/// string. Left unchecked, that meant a build with a forgotten
/// `--dart-define-from-file` launched normally, rendered the splash screen,
/// and only failed at the first network call -- as a generic connectivity
/// error, on the user's device, with nothing pointing at the real cause.
///
/// [validated] refuses to produce a config in that state, following the
/// same doctrine `DatabaseOpener`'s `CIPHER_MISSING` hard stop already
/// applies: a foundation-level guarantee that cannot be honored is a hard
/// stop, not a degraded mode. The throw lands in `bootstrap()`'s catch
/// block and renders `BootstrapErrorView`, which is exactly the landing
/// place that path already had.
class AppConfig {
  const AppConfig({required this.apiBaseUrl, required this.flavor});

  /// Reads the compile-time environment and validates it.
  ///
  /// The three raw reads live here rather than inside [validated] so that
  /// [validated] -- and therefore every failure branch below -- is
  /// reachable from a test. `String.fromEnvironment` is `const`-only and
  /// resolved at compile time, so a test cannot vary it.
  factory AppConfig.fromEnvironment() => AppConfig.validated(
    apiBaseUrl: const String.fromEnvironment('API_BASE_URL'),
    flavor: const String.fromEnvironment('FLAVOR', defaultValue: 'dev'),
    buildFlavor: appFlavor,
  );

  /// Builds an [AppConfig] from raw environment strings, or throws.
  ///
  /// [buildFlavor] is Flutter's own [appFlavor] -- the value of `--flavor`
  /// at build time, surfaced by the tool as a reserved
  /// `FLUTTER_APP_FLAVOR` dart-define (`flutter_command.dart` adds it
  /// whenever `--flavor` is passed) and `null` when `--flavor` was not
  /// given at all.
  ///
  /// Two things are checked, both of which are silent-until-production
  /// failures otherwise:
  ///
  /// 1. **An unsafe or missing [apiBaseUrl]** -- require HTTPS before
  ///    creating a client that sends passwords or refresh tokens.
  /// 2. **[flavor] not matching [buildFlavor]** -- the native side and the
  ///    Dart side disagreeing about which environment this build is. The
  ///    dangerous pairing is not hypothetical: `--flavor prod
  ///    --dart-define-from-file=env/dev.json` produces a store-signed
  ///    production app pointed at the dev backend, and nothing else in the
  ///    build would notice. A `null` [buildFlavor] fails this check too, by
  ///    design: design spec §3 makes flavors mandatory for this app
  ///    (`dev`/`stg`/`prod` exist as real Android product flavors, so a
  ///    Gradle build cannot even be produced without choosing one), which
  ///    makes an unflavored binary an unconfigured one, not a default one.
  ///
  /// Throws [StateError] -- not an [AppException] -- deliberately. The
  /// sealed `AppException` taxonomy (design spec §10) models *runtime*
  /// failures that a Bloc receives as a `Result` and renders a message for.
  /// This is neither: it is a build that should never have been produced,
  /// and there is no user-facing recovery to offer. The message is safe to
  /// log -- flavor names and base URLs are non-secret by design (§3) -- but
  /// it still names only the flavor values, since the URL adds nothing once
  /// "it is empty" has been said.
  factory AppConfig.validated({
    required String apiBaseUrl,
    required String flavor,
    required String? buildFlavor,
  }) {
    if (apiBaseUrl.isEmpty) {
      throw StateError(
        'API_BASE_URL is empty: this build was produced without '
        '--dart-define-from-file=env/<flavor>.json (see env/example.json). '
        'Refusing to start against an unconfigured backend.',
      );
    }

    final endpoint = Uri.tryParse(apiBaseUrl);
    if (endpoint == null ||
        endpoint.scheme != 'https' ||
        endpoint.host.isEmpty ||
        endpoint.userInfo.isNotEmpty) {
      throw StateError(
        'API_BASE_URL must be an HTTPS URL without credentials.',
      );
    }

    if (buildFlavor != flavor) {
      throw StateError(
        'Flavor mismatch: --flavor was '
        '${buildFlavor == null ? 'not passed' : '"$buildFlavor"'} but the '
        'FLAVOR dart-define says "$flavor". The native flavor and the '
        'dart-define-from-file must name the same environment.',
      );
    }

    return AppConfig(apiBaseUrl: apiBaseUrl, flavor: flavor);
  }

  final String apiBaseUrl;
  final String flavor;

  bool get isProd => flavor == 'prod';
}
