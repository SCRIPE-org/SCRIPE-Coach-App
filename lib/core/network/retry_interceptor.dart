import 'dart:math' as math;

import 'package:dio/dio.dart';

/// `RequestOptions.extra` key holding how many retries [RetryInterceptor]
/// has already issued for a given logical request.
///
/// Stamped onto the *copy* of [RequestOptions] used for each retry (see
/// [RetryInterceptor.onError]), so a request that fails again after being
/// retried carries its running count forward instead of resetting to zero --
/// that running count is what lets [RetryInterceptor.maxRetries] bound the
/// total number of attempts rather than just the attempts between any two
/// individual failures.
const String retryAttemptExtraKey = 'retry_attempt';

/// Retries a transiently-failed request, but only when a retry cannot
/// double-submit a mutation.
///
/// ## Why this is idempotent-only
///
/// Retrying blind to what the first attempt actually did is a correctness
/// bug, not just a nicety: the first attempt can have already reached the
/// server and been applied -- the failure was on the *response* leg, not the
/// request -- and replaying it creates a duplicate (a second attendance
/// record, a second booking). `GET`/`HEAD` carry no such risk because they
/// never mutate state, so this interceptor retries those two methods only.
/// Every other method (`POST`, `PUT`, `PATCH`, `DELETE`) is passed straight
/// through untouched, however transient the failure looks.
///
/// Non-idempotent mutations get their own retry story at the outbox layer
/// (a later task), where a client-generated idempotency key makes a replay
/// safe server-side -- a different mechanism from this interceptor, and not
/// a substitute for the method restriction above.
///
/// ## What counts as transient
///
/// - [DioExceptionType.connectionError] and every timeout variant (connect /
///   send / receive / transform) -- the request may never have reached the
///   server;
/// - a `5xx` response -- the server itself reported failure, which on a
///   `GET`/`HEAD` carries no mutation risk to repeat.
///
/// `4xx` responses (including `401`/`403`/`404`) are never retried: they are
/// the server's considered answer about *this* request, and retrying them
/// blindly would mask a real client error as flakiness. A `401` is handled
/// upstream by the token-refresh interceptor, not this one.
///
/// A [FormData] body is never retried, even if the method/status combination
/// would otherwise qualify. This app's multipart traffic is uploads, which
/// are always mutations and thus never `GET`/`HEAD` today -- the check
/// exists to keep that true if a future endpoint breaks the pattern, not
/// because multipart `GET` retries are expected to occur.
///
/// ## Backoff
///
/// The delay before retry number `attempt` (0-indexed: the first retry is
/// attempt `0`) is `baseDelay * 2^attempt + jitter`, where `jitter` is drawn
/// uniformly from `[0, baseDelay]`. The [math.Random] used for that draw can
/// be injected, so a test can seed it for a deterministic delay instead of
/// asserting on wall-clock timing.
///
/// ## Wiring
///
/// Install after the refresh interceptor in `dio.interceptors`. Dio walks
/// `onError` in the *same* order interceptors were registered (confirmed
/// against `dio-5.11.0/lib/src/dio_mixin.dart`'s `fetch` -- error handlers
/// are chained with `future.catchError(...)` inside a forward `for` loop,
/// unlike the request/response "onion" model other HTTP clients use), so
/// registering this interceptor after the refresh one puts it later in that
/// walk. In practice the two never actually compete for the same failure --
/// the refresh interceptor only acts on `401`s and this one deliberately
/// excludes them (`_isRetriableFailure`) -- but the order still matters for
/// one path: the refresh interceptor's *replay* runs on a bare `Dio` with no
/// interceptors at all, so a `5xx` on a replayed request is never seen by
/// this interceptor regardless of registration order. That is a known,
/// accepted gap, not something reordering these two can fix.
///
/// Pass the *same* [Dio] instance this interceptor is attached to as [dio].
/// Retrying re-enters the full interceptor chain from `onRequest`, so a
/// retried request is re-stamped with the current auth token and can still
/// trigger its own token refresh if it 401s.
class RetryInterceptor extends Interceptor {
  RetryInterceptor({
    required this._dio,
    this.maxRetries = 3,
    this.baseDelay = const Duration(milliseconds: 400),
    math.Random? random,
  }) : _random = random ?? math.Random();

  static const Set<String> _retriableMethods = <String>{'GET', 'HEAD'};

  final Dio _dio;

  /// Maximum number of retries per request. A request that keeps failing is
  /// attempted up to `maxRetries + 1` times in total (the original attempt
  /// plus retries).
  final int maxRetries;

  /// Base duration for the exponential backoff; see the class doc for the
  /// exact formula.
  final Duration baseDelay;

  final math.Random _random;

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;

    if (!_retriableMethods.contains(options.method.toUpperCase())) {
      handler.next(err);
      return;
    }
    if (options.data is FormData) {
      handler.next(err);
      return;
    }
    if (!_isRetriableFailure(err)) {
      handler.next(err);
      return;
    }

    final attempt = (options.extra[retryAttemptExtraKey] as int?) ?? 0;
    if (attempt >= maxRetries) {
      handler.next(err);
      return;
    }

    await Future<void>.delayed(_delayForAttempt(attempt));

    // A fresh copy, not a mutation of `options`: `err.requestOptions` stays
    // a faithful record of what actually went out (of use to a logging
    // interceptor downstream), and `copyWith()` hands back a new `extra`
    // map so stamping the attempt count here can never bleed back into it.
    final retryOptions = options.copyWith();
    retryOptions.extra[retryAttemptExtraKey] = attempt + 1;

    try {
      final response = await _dio.fetch<dynamic>(retryOptions);
      handler.resolve(response);
    } on DioException catch (retryError) {
      // The retried request is dispatched on `_dio`, so it re-enters this
      // same interceptor: a further-retriable failure has already either
      // been retried again or exhausted `maxRetries` by the time control
      // returns here. This catch only shapes the terminal rejection for
      // whichever failure ends the chain.
      handler.reject(retryError);
    }
  }

  bool _isRetriableFailure(DioException err) {
    switch (err.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return true;
      case DioExceptionType.badResponse:
        final statusCode = err.response?.statusCode;
        return statusCode != null && statusCode >= 500 && statusCode < 600;
      case DioExceptionType.badCertificate:
      case DioExceptionType.cancel:
      case DioExceptionType.unknown:
        return false;
    }
  }

  Duration _delayForAttempt(int attempt) {
    final exponential = baseDelay * (1 << attempt);
    final baseMicros = baseDelay.inMicroseconds;
    final jitterMicros = baseMicros > 0 ? _random.nextInt(baseMicros + 1) : 0;
    return exponential + Duration(microseconds: jitterMicros);
  }
}
