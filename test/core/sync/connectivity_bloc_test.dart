import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/sync/connectivity_bloc.dart';

void main() {
  group('ConnectivityBloc', () {
    test('defaults to Online before the injected stream emits anything', () {
      final bloc = ConnectivityBloc(const Stream<bool>.empty());
      addTearDown(bloc.close);

      expect(bloc.state, const Online());
    });

    test('an explicit initial state overrides the Online default', () {
      final bloc = ConnectivityBloc(
        const Stream<bool>.empty(),
        initial: const Offline(),
      );
      addTearDown(bloc.close);

      expect(bloc.state, const Offline());
    });

    blocTest<ConnectivityBloc, ConnectivityState>(
      'a false event from the injected stream transitions to Offline',
      build: () {
        final controller = StreamController<bool>();
        addTearDown(controller.close);
        return ConnectivityBloc(controller.stream)
          ..add(const ConnectivityChanged(false));
      },
      expect: () => const [Offline()],
    );

    blocTest<ConnectivityBloc, ConnectivityState>(
      'a true event from the injected stream transitions to Online',
      build: () {
        final controller = StreamController<bool>();
        addTearDown(controller.close);
        return ConnectivityBloc(controller.stream, initial: const Offline())
          ..add(const ConnectivityChanged(true));
      },
      expect: () => const [Online()],
    );

    test('a value pushed through the injected stream reaches the bloc as '
        'state', () async {
      final controller = StreamController<bool>();
      final bloc = ConnectivityBloc(controller.stream);
      addTearDown(() async {
        await bloc.close();
        await controller.close();
      });

      final states = <ConnectivityState>[];
      final subscription = bloc.stream.listen(states.add);
      addTearDown(subscription.cancel);

      controller.add(false);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(states, contains(const Offline()));
    });
  });
}
