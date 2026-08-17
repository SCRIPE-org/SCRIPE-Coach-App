import 'package:dio/dio.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';

/// Translates dio-level failures into the app's [AppException] taxonomy, so
/// nothing above the network layer (repositories, blocs, UI) ever has to
/// know dio exists.
///
/// Accepts either a [DioException] (the normal case -- every failed dio
/// request throws one) or a raw [Response] (for call sites that inspect a
/// response's status code directly instead of relying on dio to throw).
///
/// ## Status-code table
///
/// This is the SCRIPE backend's actual contract (verified against the
/// .NET Identity backend's source, not assumed from a generic REST
/// convention):
///
/// - connection errors (including socket failures -- dio surfaces both as
///   [DioExceptionType.connectionError]) -> [NetworkException]
/// - connect/send/receive/transform timeouts -> [TimeoutException]
/// - 401 -> [UnauthorizedException] (`code` from the response body's
///   `errorCode` field, e.g. `SESSION_EXPIRED`)
/// - 403 -> [ForbiddenException]
/// - **422 -> [ValidationException]** -- **not 400**. This backend returns
///   FluentValidation failures as 422, so a naive "400 = validation"
///   mapping would silently misclassify every validation error on this API
///   as [UnknownException]. See [_extractFieldErrors] for what
///   `fieldErrors` actually contains -- this backend never sends a real
///   per-field map on this path, only a single combined message.
/// - 409 -> [ConflictException]
/// - 5xx -> [ServerException]
/// - anything else (400, 404, 429, badCertificate, cancel, unknown dio
///   failures, ...) -> [UnknownException]
class ErrorMapper {
  const ErrorMapper._();

  /// Maps [errorOrResponse] -- a [DioException] or a [Response] -- to an
  /// [AppException] per the table above.
  static AppException map(Object errorOrResponse) {
    if (errorOrResponse is DioException) {
      return _mapDioException(errorOrResponse);
    }
    if (errorOrResponse is Response) {
      return _mapResponse(
        errorOrResponse.statusCode,
        errorOrResponse.data,
        null,
      );
    }
    return UnknownException(debugMessage: errorOrResponse.toString());
  }

  static AppException _mapDioException(DioException error) {
    // An interceptor that already classified the failure wins over any
    // re-derivation from the response. `RefreshInterceptor` rejects with the
    // *refresh* call's verdict (e.g. `SESSION_REVOKED`, or a
    // `NetworkException` when the refresh never reached the server) attached
    // to a `DioException` whose response is still the original 401 -- without
    // this passthrough, that verdict would be silently replaced by whatever
    // code the original response body happened to carry.
    final classified = error.error;
    if (classified is AppException) return classified;

    switch (error.type) {
      case DioExceptionType.connectionError:
        return NetworkException(debugMessage: error.message);
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return TimeoutException(debugMessage: error.message);
      case DioExceptionType.badResponse:
        final response = error.response;
        if (response == null) {
          // Shouldn't happen -- badResponse is only thrown once a response
          // has actually arrived -- but fall back rather than crash the
          // mapper if some future dio version proves that assumption wrong.
          return UnknownException(debugMessage: error.message);
        }
        return _mapResponse(response.statusCode, response.data, error.message);
      case DioExceptionType.badCertificate:
      case DioExceptionType.cancel:
      case DioExceptionType.unknown:
        return UnknownException(debugMessage: error.message);
    }
  }

  static AppException _mapResponse(
    int? statusCode,
    dynamic body,
    String? debugMessage,
  ) {
    final code = _extractCode(body);
    switch (statusCode) {
      case 401:
        return UnauthorizedException(code: code, debugMessage: debugMessage);
      case 403:
        return ForbiddenException(code: code, debugMessage: debugMessage);
      case 409:
        return ConflictException(code: code, debugMessage: debugMessage);
      case 422:
        return ValidationException(
          fieldErrors: _extractFieldErrors(body),
          code: code,
          debugMessage: debugMessage,
        );
      default:
        if (statusCode != null && statusCode >= 500 && statusCode < 600) {
          return ServerException(code: code, debugMessage: debugMessage);
        }
        return UnknownException(code: code, debugMessage: debugMessage);
    }
  }

  /// Pulls the backend's machine-readable `errorCode` field (e.g.
  /// `SESSION_EXPIRED`, `AUTH_ACCOUNT_DEACTIVATED`) out of a JSON error
  /// body, if present.
  ///
  /// The field is `errorCode`, not `code` -- verified against the real
  /// wire shape while implementing Task 13 (`AuthApi`): the backend's
  /// `ErrorResponse` record (`Core.Application.Common.ErrorResponse`) has
  /// a property named `ErrorCode`, camelCased by the API's JSON options
  /// (`AddJsonOptions` in `ServiceExtensions.cs`, and independently
  /// confirmed by `AppJsonContext`'s `[JsonSerializable(typeof(ErrorResponse))]`
  /// + `PropertyNamingPolicy = JsonKnownNamingPolicy.CamelCase`) to
  /// `errorCode`. This class previously read `code`, a field this backend
  /// never sends -- every mapped [AppException.code] silently came back
  /// `null`, which meant `RefreshInterceptor`'s `accountDeactivatedCode`
  /// branch (see its doc comment) could never match a real response and a
  /// deactivated coach's device would skip the stronger local purge that
  /// branch exists to trigger.
  static String? _extractCode(dynamic body) {
    if (body is Map && body['errorCode'] is String) {
      return body['errorCode'] as String;
    }
    return null;
  }

  /// Synthetic [ValidationException.fieldErrors] key for a validation
  /// failure this backend did not attribute to any specific field. See
  /// [_extractFieldErrors] -- on the real, reachable 422 path this is the
  /// *only* key that is ever populated. Named after the same convention as
  /// Django REST Framework's `non_field_errors`, since that is exactly what
  /// this is.
  static const String nonFieldErrorsKey = '_general';

  /// Builds [ValidationException.fieldErrors] from a 422 body.
  ///
  /// Verified against the real backend while implementing Task 13
  /// (`Core.Application.Behaviors.ValidationBehavior<TRequest,TResponse>`
  /// + `Core.Application.Common.ErrorResponse.FromError`): every
  /// FluentValidation failure on this API is collapsed into **one combined,
  /// already-localized string** --
  /// `string.Join("; ", failures.Select(f => f.ErrorMessage))` -- and
  /// wrapped as `Error.Validation(joinedMessage)`, whose `Code` is always
  /// the literal `"Error.Validation"` (not per-rule) and whose `Message` is
  /// that joined string. `ErrorResponse.FromError` only ever constructs
  /// `ErrorResponse(statusCode, error.Code, error.Message)` -- the
  /// 3-argument overload -- so the fourth field, `Errors`
  /// (`IEnumerable<string>?`), is **never populated** on this path; it
  /// stays `null` and (per `AppJsonContext`'s
  /// `DefaultIgnoreCondition.WhenWritingNull`) is omitted from the JSON
  /// entirely. There is consequently no per-field attribution anywhere in
  /// a real 422 response body from this endpoint family: no
  /// `{"email": ["required"]}`-shaped map exists to parse. (A genuinely
  /// map-shaped `errors: {field: [msgs]}` does exist elsewhere on this
  /// backend -- ASP.NET's automatic `[ApiController]` model-validation
  /// response for a malformed request body -- but that arrives as a `400`
  /// `ValidationProblemDetails`, a different shape this app currently maps
  /// to [UnknownException], not [ValidationException]; the map-parsing
  /// branch below is kept in case a future endpoint routes that shape
  /// through here, not because today's 422 path uses it.)
  ///
  /// So: parse a real per-field map if one is ever present (forward/
  /// defensive), otherwise fall back to the body's `message` string under
  /// [nonFieldErrorsKey] -- that is the only thing this backend actually
  /// sends today, and dropping it silently would leave a validation
  /// failure with no error text to show at all. Anything that matches
  /// neither shape (malformed/non-JSON body, empty message) degrades to an
  /// empty map rather than throwing.
  static Map<String, List<String>> _extractFieldErrors(dynamic body) {
    if (body is! Map) return const {};

    final errors = body['errors'];
    if (errors is Map) {
      final result = <String, List<String>>{};
      for (final entry in errors.entries) {
        final value = entry.value;
        if (value is List) {
          result[entry.key.toString()] = value
              .map((e) => e.toString())
              .toList();
        }
      }
      if (result.isNotEmpty) return result;
    }

    final message = body['message'];
    if (message is String && message.isNotEmpty) {
      return {
        nonFieldErrorsKey: [message],
      };
    }

    return const {};
  }
}
