import 'package:dio/dio.dart';

/// Thin wrapper around the single configured [Dio] client the app talks to
/// the SCRIPE backend through.
///
/// Owns exactly the wiring the brief specifies -- base URL and timeouts --
/// and nothing else. Auth injection, token refresh, and retry are separate
/// interceptors layered on top rather than behavior this class knows
/// about:
///
/// - [interceptors] lets the composition root supply the initial chain at
///   construction time (this task's `AuthInterceptor` belongs first, since
///   later interceptors -- Task 11's `RefreshInterceptor`, Task 12's
///   `RetryInterceptor` -- rely on the access token / `Accept-Language`
///   already being stamped on the request they see).
/// - [dio] is exposed so those later tasks can extend the chain after
///   construction too (`apiClient.dio.interceptors.add(...)`), without
///   this class ever needing to know an interceptor beyond the ones it was
///   handed exists.
class ApiClient {
  ApiClient({
    required String baseUrl,
    List<Interceptor> interceptors = const [],
  }) : _dio = Dio(
         BaseOptions(
           baseUrl: baseUrl,
           connectTimeout: const Duration(seconds: 10),
           receiveTimeout: const Duration(seconds: 30),
           sendTimeout: const Duration(seconds: 60),
         ),
       ) {
    _dio.interceptors.addAll(interceptors);
  }

  final Dio _dio;

  /// The underlying [Dio] client. Exposed for later interceptors to be
  /// appended to `dio.interceptors`, and so callers can issue requests
  /// directly.
  Dio get dio => _dio;
}
