import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/config/app_config.dart';

void main() {
  test('AppConfig reads flavor and base url', () {
    const config = AppConfig(apiBaseUrl: 'https://x/api/v1', flavor: 'dev');
    expect(config.isProd, isFalse);
    expect(config.apiBaseUrl, endsWith('/api/v1'));
  });

  group('AppConfig.validated (misconfiguration fails closed)', () {
    // `AppConfig.fromEnvironment()` itself is not directly testable --
    // `String.fromEnvironment` is const and resolved at compile time, so a
    // test cannot vary it. That is exactly why the raw reads live in
    // `fromEnvironment` and every decision lives in `validated`: this group
    // exercises the real branch bodies, and `fromEnvironment` is left as a
    // three-line adapter with nothing in it to get wrong.
    test('accepts a build whose --flavor matches its FLAVOR dart-define', () {
      final config = AppConfig.validated(
        apiBaseUrl: 'https://api.dev.scripe.example/api/v1',
        flavor: 'dev',
        buildFlavor: 'dev',
      );

      expect(config.apiBaseUrl, 'https://api.dev.scripe.example/api/v1');
      expect(config.flavor, 'dev');
      expect(config.isProd, isFalse);
    });

    for (final url in [
      'http://api.test/api/v1',
      '/api/v1',
      'https:///api',
      'https://coach@api.test',
    ]) {
      test('rejects unsafe API base $url before client creation', () {
        expect(
          () => AppConfig.validated(
            apiBaseUrl: url,
            flavor: 'dev',
            buildFlavor: 'dev',
          ),
          throwsStateError,
        );
      });
    }

    test('throws when API_BASE_URL is missing (empty)', () {
      // The failure this closes: `String.fromEnvironment` cannot report
      // "not defined", so a forgotten --dart-define-from-file used to boot
      // the app normally and only surface at the first request, as a
      // generic network error on the user's device.
      expect(
        () => AppConfig.validated(
          apiBaseUrl: '',
          flavor: 'dev',
          buildFlavor: 'dev',
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('API_BASE_URL'),
          ),
        ),
      );
    });

    test('throws when --flavor and the FLAVOR dart-define disagree', () {
      // The dangerous pairing, spelled out: a store-signed production build
      // pointed at the dev backend.
      expect(
        () => AppConfig.validated(
          apiBaseUrl: 'https://api.dev.scripe.example/api/v1',
          flavor: 'dev',
          buildFlavor: 'prod',
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            allOf(contains('"prod"'), contains('"dev"')),
          ),
        ),
      );
    });

    test('throws when --flavor was not passed at all', () {
      // Design spec §3 makes flavors mandatory (dev/stg/prod are real
      // Android product flavors), so a null appFlavor is an unconfigured
      // build, not a defaulted one.
      expect(
        () => AppConfig.validated(
          apiBaseUrl: 'https://api.dev.scripe.example/api/v1',
          flavor: 'dev',
          buildFlavor: null,
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('not passed'),
          ),
        ),
      );
    });

    test('checks the base URL before the flavor pair', () {
      // Both wrong at once reports the more fundamental one first, so the
      // message points at the missing --dart-define-from-file rather than
      // at a flavor mismatch that is really a symptom of it.
      expect(
        () => AppConfig.validated(
          apiBaseUrl: '',
          flavor: 'dev',
          buildFlavor: 'prod',
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('API_BASE_URL'),
          ),
        ),
      );
    });
  });
}
