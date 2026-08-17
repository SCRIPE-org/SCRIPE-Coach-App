import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scripe_coach/core/auth/token_vault.dart';
import 'package:scripe_coach/core/network/auth_interceptor.dart';

class MockTokenVault extends Mock implements TokenVault {}

/// Captures whatever [RequestOptions] the interceptor hands to
/// [next] instead of actually completing dio's internal (package-private)
/// completer -- lets the test assert on the mutated options without
/// reaching into dio's `@protected` internals.
class _CapturingHandler extends RequestInterceptorHandler {
  RequestOptions? captured;

  @override
  void next(RequestOptions requestOptions) {
    captured = requestOptions;
  }
}

void main() {
  late MockTokenVault vault;

  setUp(() {
    vault = MockTokenVault();
  });

  group('when the vault has an active session', () {
    test('injects Authorization: Bearer <access> and stamps extra', () async {
      when(() => vault.readSession()).thenAnswer(
        (_) async => SessionTokens(
          accessToken: 'the-access-token',
          refreshToken: 'the-refresh-token',
          accessExpiresAt: DateTime.utc(2026, 1, 1),
        ),
      );
      final interceptor = AuthInterceptor(vault, localeTag: () => 'en');
      final handler = _CapturingHandler();

      await interceptor.onRequest(RequestOptions(path: '/ping'), handler);

      final options = handler.captured;
      expect(options, isNotNull);
      expect(options!.headers['Authorization'], 'Bearer the-access-token');
      expect(options.extra['auth_access_token'], 'the-access-token');
    });
  });

  group('when the vault has no session', () {
    test('adds no Authorization header and does not throw', () async {
      when(() => vault.readSession()).thenAnswer((_) async => null);
      final interceptor = AuthInterceptor(vault, localeTag: () => 'en');
      final handler = _CapturingHandler();

      await expectLater(
        interceptor.onRequest(RequestOptions(path: '/ping'), handler),
        completes,
      );

      final options = handler.captured;
      expect(options, isNotNull);
      expect(options!.headers.containsKey('Authorization'), isFalse);
      expect(options.extra.containsKey('auth_access_token'), isFalse);
    });
  });

  group('Accept-Language', () {
    test('is set from the injected localeTag callback', () async {
      when(() => vault.readSession()).thenAnswer((_) async => null);
      final interceptor = AuthInterceptor(vault, localeTag: () => 'ar');
      final handler = _CapturingHandler();

      await interceptor.onRequest(RequestOptions(path: '/ping'), handler);

      expect(handler.captured!.headers['Accept-Language'], 'ar');
    });

    test('is re-read per request, not cached from construction', () async {
      when(() => vault.readSession()).thenAnswer((_) async => null);
      var currentLocale = 'en';
      final interceptor = AuthInterceptor(
        vault,
        localeTag: () => currentLocale,
      );

      final firstHandler = _CapturingHandler();
      await interceptor.onRequest(RequestOptions(path: '/ping'), firstHandler);
      expect(firstHandler.captured!.headers['Accept-Language'], 'en');

      currentLocale = 'ar';
      final secondHandler = _CapturingHandler();
      await interceptor.onRequest(RequestOptions(path: '/ping'), secondHandler);
      expect(secondHandler.captured!.headers['Accept-Language'], 'ar');
    });

    test('is set on requests even when there is no session', () async {
      when(() => vault.readSession()).thenAnswer((_) async => null);
      final interceptor = AuthInterceptor(vault, localeTag: () => 'en');
      final handler = _CapturingHandler();

      await interceptor.onRequest(RequestOptions(path: '/ping'), handler);

      expect(handler.captured!.headers['Accept-Language'], 'en');
    });
  });
}
