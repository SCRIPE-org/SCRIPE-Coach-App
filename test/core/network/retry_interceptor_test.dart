import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/network/retry_interceptor.dart';

/// Records every [RequestOptions] handed to the adapter and delegates the
/// actual response/failure to [_handler], so a test can script exactly what
/// happens on each successive call (e.g. "503, 503, then 200").
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(int status, Map<String, dynamic> body) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );

/// A handler that returns [statusCode] for the first [failCount] calls, then
/// 200 for every call after that.
Future<ResponseBody> Function(RequestOptions) _failThenSucceed({
  required int failCount,
  int statusCode = 503,
}) {
  var calls = 0;
  return (_) async {
    calls += 1;
    if (calls <= failCount) {
      return _jsonBody(statusCode, <String, dynamic>{'code': 'SERVER_ERROR'});
    }
    return _jsonBody(200, <String, dynamic>{'ok': true});
  };
}

/// A handler that throws a connection-error [DioException] for the first
/// [failCount] calls, then returns 200.
Future<ResponseBody> Function(RequestOptions) _connectionErrorThenSucceed({
  required int failCount,
}) {
  var calls = 0;
  return (options) async {
    calls += 1;
    if (calls <= failCount) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      );
    }
    return _jsonBody(200, <String, dynamic>{'ok': true});
  };
}

void main() {
  ({Dio dio, _FakeAdapter adapter}) buildStack({
    required Future<ResponseBody> Function(RequestOptions) handler,
    int maxRetries = 3,
    Duration baseDelay = const Duration(milliseconds: 1),
  }) {
    final adapter = _FakeAdapter(handler);
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..httpClientAdapter = adapter;
    dio.interceptors.add(
      RetryInterceptor(
        dio: dio,
        maxRetries: maxRetries,
        baseDelay: baseDelay,
        // Fixed seed: deterministic jitter, no reliance on wall-clock
        // timing in assertions.
        random: math.Random(1),
      ),
    );
    return (dio: dio, adapter: adapter);
  }

  group('construction defaults', () {
    test('maxRetries defaults to 3 and baseDelay to 400ms', () {
      final interceptor = RetryInterceptor(dio: Dio());

      expect(interceptor.maxRetries, 3);
      expect(interceptor.baseDelay, const Duration(milliseconds: 400));
    });
  });

  group('idempotent methods are retried', () {
    test('GET with two 503s then 200 succeeds with 3 adapter calls', () async {
      final stack = buildStack(handler: _failThenSucceed(failCount: 2));

      final response = await stack.dio.get<dynamic>('/coach/sessions');

      expect(response.statusCode, 200);
      expect(stack.adapter.requests, hasLength(3));
      // The request that finally succeeded carried two prior retries.
      expect(
        stack.adapter.requests.last.extra[retryAttemptExtraKey],
        2,
        reason: 'the third call is retry #2 (0-indexed)',
      );
    });

    test('stamps the running attempt count on each retried request', () async {
      final stack = buildStack(handler: _failThenSucceed(failCount: 2));

      await stack.dio.get<dynamic>('/coach/sessions');

      final attempts = stack.adapter.requests
          .map((r) => r.extra[retryAttemptExtraKey])
          .toList();
      expect(attempts, <Object?>[null, 1, 2]);
    });

    test('HEAD is retried the same as GET', () async {
      final stack = buildStack(handler: _failThenSucceed(failCount: 1));

      final response = await stack.dio.head<dynamic>('/coach/sessions');

      expect(response.statusCode, 200);
      expect(stack.adapter.requests, hasLength(2));
    });

    test('a connection error is retried', () async {
      final stack = buildStack(
        handler: _connectionErrorThenSucceed(failCount: 1),
      );

      final response = await stack.dio.get<dynamic>('/coach/sessions');

      expect(response.statusCode, 200);
      expect(stack.adapter.requests, hasLength(2));
    });

    test('gives up once maxRetries is exhausted and surfaces the failure',
        () async {
      final stack = buildStack(
        handler: _failThenSucceed(failCount: 100),
        maxRetries: 2,
      );

      DioException? thrown;
      try {
        await stack.dio.get<dynamic>('/coach/sessions');
      } on DioException catch (e) {
        thrown = e;
      }

      expect(thrown, isNotNull);
      expect(thrown!.response?.statusCode, 503);
      // Original attempt + 2 retries = 3 calls total.
      expect(stack.adapter.requests, hasLength(3));
    });

    test('maxRetries: 0 disables retrying entirely', () async {
      final stack = buildStack(
        handler: _failThenSucceed(failCount: 100),
        maxRetries: 0,
      );

      DioException? thrown;
      try {
        await stack.dio.get<dynamic>('/coach/sessions');
      } on DioException catch (e) {
        thrown = e;
      }

      expect(thrown, isNotNull);
      expect(stack.adapter.requests, hasLength(1));
    });
  });

  group('mutating methods are never retried', () {
    test('POST with 503 is not retried (1 call)', () async {
      final stack = buildStack(handler: _failThenSucceed(failCount: 100));

      DioException? thrown;
      try {
        await stack.dio.post<dynamic>('/coach/attendance');
      } on DioException catch (e) {
        thrown = e;
      }

      expect(thrown, isNotNull);
      expect(thrown!.response?.statusCode, 503);
      expect(stack.adapter.requests, hasLength(1));
    });

    test('PATCH with a connection error is not retried', () async {
      final stack = buildStack(
        handler: _connectionErrorThenSucceed(failCount: 100),
      );

      DioException? thrown;
      try {
        await stack.dio.patch<dynamic>('/coach/profile');
      } on DioException catch (e) {
        thrown = e;
      }

      expect(thrown, isNotNull);
      expect(stack.adapter.requests, hasLength(1));
    });
  });

  group('non-retriable failures on an idempotent method', () {
    test('GET 404 is not retried', () async {
      final stack = buildStack(
        handler: (_) async =>
            _jsonBody(404, <String, dynamic>{'code': 'NOT_FOUND'}),
      );

      DioException? thrown;
      try {
        await stack.dio.get<dynamic>('/coach/sessions/missing');
      } on DioException catch (e) {
        thrown = e;
      }

      expect(thrown, isNotNull);
      expect(thrown!.response?.statusCode, 404);
      expect(stack.adapter.requests, hasLength(1));
    });

    test('GET 401 is not retried by this interceptor', () async {
      // A 401 is the refresh interceptor's job; this interceptor must not
      // treat it as transient and eat it before that one runs.
      final stack = buildStack(
        handler: (_) async =>
            _jsonBody(401, <String, dynamic>{'code': 'SESSION_EXPIRED'}),
      );

      DioException? thrown;
      try {
        await stack.dio.get<dynamic>('/coach/sessions');
      } on DioException catch (e) {
        thrown = e;
      }

      expect(thrown, isNotNull);
      expect(thrown!.response?.statusCode, 401);
      expect(stack.adapter.requests, hasLength(1));
    });
  });

  group('multipart is never retried', () {
    test(
      'a GET carrying a FormData body is not retried even though '
      'method + status would otherwise qualify',
      () async {
        final stack = buildStack(handler: _failThenSucceed(failCount: 100));

        DioException? thrown;
        try {
          await stack.dio.get<dynamic>(
            '/coach/media',
            data: FormData.fromMap(<String, dynamic>{'note': 'training'}),
          );
        } on DioException catch (e) {
          thrown = e;
        }

        expect(thrown, isNotNull);
        expect(thrown!.response?.statusCode, 503);
        expect(stack.adapter.requests, hasLength(1));
      },
    );
  });
}
