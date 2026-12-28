import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/errors/result.dart';
import 'package:scripe_coach/core/sync/sync_service.dart';

void main() {
  group('NoopSyncService', () {
    const service = NoopSyncService();

    test('never assumes ownership of an existing operation', () async {
      expect(await service.ownsPendingOperations(const ['unbound']), isFalse);
    });

    test('does not claim a backend session is valid', () async {
      expect(await service.isSessionValid(), isFalse);
    });

    test(
      'reports an explicit failure instead of acknowledging a push',
      () async {
        final result = await service.pushBatch(const []);

        expect(result, isA<Failure<void>>());
        expect((result as Failure<void>).error.code, 'SYNC_NOT_CONFIGURED');
      },
    );
  });
}
