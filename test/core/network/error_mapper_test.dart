import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/network/error_mapper.dart';

RequestOptions _options() => RequestOptions(path: '/x');

Response<dynamic> _response(int? statusCode, {dynamic data}) =>
    Response<dynamic>(
      requestOptions: _options(),
      statusCode: statusCode,
      data: data,
    );

DioException _badResponse(int statusCode, {dynamic data}) => DioException(
  requestOptions: _options(),
  type: DioExceptionType.badResponse,
  response: _response(statusCode, data: data),
  message: 'bad response $statusCode',
);

void main() {
  group('ErrorMapper.map -- status code table (from a DioException)', () {
    // Table-driven over the full brief status list. 422 is deliberately
    // included here even though it needs its own dedicated field-error
    // assertions below -- this loop only checks the exception *type* per
    // status code; the shape of ValidationException.fieldErrors is
    // verified separately.
    final table = <int, Type>{
      401: UnauthorizedException,
      403: ForbiddenException,
      409: ConflictException,
      422: ValidationException,
      500: ServerException,
      503: ServerException,
      599: ServerException,
      400: UnknownException, // NOT validation on this backend -- 422 is.
      404: UnknownException,
      429: UnknownException,
    };

    for (final entry in table.entries) {
      test('${entry.key} -> ${entry.value}', () {
        final result = ErrorMapper.map(
          _badResponse(entry.key, data: {'errorCode': 'X'}),
        );
        expect(result.runtimeType, entry.value);
      });
    }
  });

  group('ErrorMapper.map -- accepts a raw Response directly (not just DioException)', () {
    test('409 Response -> ConflictException', () {
      final result = ErrorMapper.map(_response(409, data: {'errorCode': 'X'}));
      expect(result, isA<ConflictException>());
    });

    test('422 Response with a real per-field errors map -> ValidationException '
        'parses it (defensive/forward-compat branch -- see '
        "ErrorMapper._extractFieldErrors' doc comment: this backend's real "
        '422 path never actually sends this shape, only ASP.NET\'s automatic '
        '400 model-validation response does)', () {
      final result = ErrorMapper.map(
        _response(
          422,
          data: {
            'errors': {
              'email': ['required'],
            },
          },
        ),
      );
      expect(result, isA<ValidationException>());
      expect((result as ValidationException).fieldErrors, {
        'email': ['required'],
      });
    });
  });

  group('422 -> ValidationException field-error parsing', () {
    test(
      'a real per-field errors map is parsed when present (defensive branch)',
      () {
        final result = ErrorMapper.map(
          _badResponse(
            422,
            data: {
              'errors': {
                'email': ['required'],
                'password': ['too short', 'must contain a digit'],
              },
            },
          ),
        );

        expect(result, isA<ValidationException>());
        final validation = result as ValidationException;
        expect(validation.fieldErrors, {
          'email': ['required'],
          'password': ['too short', 'must contain a digit'],
        });
      },
    );

    test('the real backend 422 shape (ValidationBehavior.cs: no errors map, '
        'one joined message) lands under ErrorMapper.nonFieldErrorsKey', () {
      final result = ErrorMapper.map(
        _badResponse(
          422,
          data: {
            'statusCode': 422,
            'errorCode': 'Error.Validation',
            'message':
                "'Username' must not be empty. 'Password' must not be empty.",
          },
        ),
      );

      expect(result, isA<ValidationException>());
      final validation = result as ValidationException;
      expect(validation.fieldErrors, {
        ErrorMapper.nonFieldErrorsKey: [
          "'Username' must not be empty. 'Password' must not be empty.",
        ],
      });
    });

    test('empty fieldErrors when the body has neither errors nor message', () {
      final result = ErrorMapper.map(
        _badResponse(422, data: {'errorCode': 'VALIDATION'}),
      );

      expect(result, isA<ValidationException>());
      expect((result as ValidationException).fieldErrors, isEmpty);
    });

    test(
      'empty fieldErrors (not a crash) when the body is not JSON at all',
      () {
        final result = ErrorMapper.map(_badResponse(422, data: 'not json'));

        expect(result, isA<ValidationException>());
        expect((result as ValidationException).fieldErrors, isEmpty);
      },
    );
  });

  group('backend error code propagation', () {
    test(
      '401 carries the body\'s errorCode field onto UnauthorizedException',
      () {
        final result = ErrorMapper.map(
          _badResponse(401, data: {'errorCode': 'SESSION_EXPIRED'}),
        );

        expect(result, isA<UnauthorizedException>());
        expect((result as UnauthorizedException).code, 'SESSION_EXPIRED');
      },
    );

    test('401 with AUTH_ACCOUNT_DEACTIVATED code is preserved', () {
      final result = ErrorMapper.map(
        _badResponse(401, data: {'errorCode': 'AUTH_ACCOUNT_DEACTIVATED'}),
      );

      expect(
        (result as UnauthorizedException).code,
        'AUTH_ACCOUNT_DEACTIVATED',
      );
    });
  });

  group('network-level DioException types (no response reached)', () {
    test('connectionError -> NetworkException', () {
      final error = DioException(
        requestOptions: _options(),
        type: DioExceptionType.connectionError,
        message: 'The connection errored: socket failure',
      );
      expect(ErrorMapper.map(error), isA<NetworkException>());
    });

    test('connectionTimeout -> TimeoutException', () {
      final error = DioException(
        requestOptions: _options(),
        type: DioExceptionType.connectionTimeout,
      );
      expect(ErrorMapper.map(error), isA<TimeoutException>());
    });

    test('sendTimeout -> TimeoutException', () {
      final error = DioException(
        requestOptions: _options(),
        type: DioExceptionType.sendTimeout,
      );
      expect(ErrorMapper.map(error), isA<TimeoutException>());
    });

    test('receiveTimeout -> TimeoutException', () {
      final error = DioException(
        requestOptions: _options(),
        type: DioExceptionType.receiveTimeout,
      );
      expect(ErrorMapper.map(error), isA<TimeoutException>());
    });

    test('transformTimeout -> TimeoutException', () {
      final error = DioException(
        requestOptions: _options(),
        type: DioExceptionType.transformTimeout,
      );
      expect(ErrorMapper.map(error), isA<TimeoutException>());
    });

    test('cancel -> UnknownException (else bucket)', () {
      final error = DioException(
        requestOptions: _options(),
        type: DioExceptionType.cancel,
      );
      expect(ErrorMapper.map(error), isA<UnknownException>());
    });

    test('badCertificate -> UnknownException (else bucket)', () {
      final error = DioException(
        requestOptions: _options(),
        type: DioExceptionType.badCertificate,
      );
      expect(ErrorMapper.map(error), isA<UnknownException>());
    });

    test('unknown with no response -> UnknownException', () {
      final error = DioException(requestOptions: _options());
      expect(ErrorMapper.map(error), isA<UnknownException>());
    });
  });

  group('ErrorMapper.map -- an interceptor\'s own verdict wins', () {
    // RefreshInterceptor rejects with the *refresh* call's verdict attached
    // to a DioException that still carries the original 401. Re-deriving
    // from that response would replace the real reason with whatever code
    // the first failed request happened to come back with, and AuthBloc
    // would never see the branch it has to act on.
    test('an attached AppException passes through untouched', () {
      final classified = const UnauthorizedException(code: 'SESSION_REVOKED');
      final error = DioException(
        requestOptions: _options(),
        type: DioExceptionType.badResponse,
        response: _response(401, data: {'errorCode': 'SESSION_EXPIRED'}),
        error: classified,
      );

      final mapped = ErrorMapper.map(error);

      expect(identical(mapped, classified), isTrue);
      expect(mapped.code, 'SESSION_REVOKED');
    });

    test('a transient verdict is not re-read as unauthorized', () {
      final error = DioException(
        requestOptions: _options(),
        error: const NetworkException(debugMessage: 'refresh never landed'),
      );

      expect(ErrorMapper.map(error), isA<NetworkException>());
    });

    test('a non-AppException error field does not disturb the table', () {
      final error = DioException(
        requestOptions: _options(),
        type: DioExceptionType.badResponse,
        response: _response(403),
        error: const FormatException('some socket detail'),
      );

      expect(ErrorMapper.map(error), isA<ForbiddenException>());
    });
  });
}
