import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/errors/result.dart';

void main() {
  test('fold routes success and failure', () {
    const Result<int> ok = Success(2);
    const Result<int> bad = Failure(NetworkException());
    expect(ok.fold(onSuccess: (v) => v * 2, onFailure: (_) => -1), 4);
    expect(bad.fold(onSuccess: (v) => v, onFailure: (e) => -1), -1);
  });
  test('validation exception carries field errors', () {
    const e = ValidationException(
      fieldErrors: {
        'email': ['invalid'],
      },
    );
    expect(e.fieldErrors['email'], ['invalid']);
  });
}
