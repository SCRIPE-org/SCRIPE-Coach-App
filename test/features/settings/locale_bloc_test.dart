import 'dart:ui' show Locale;

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/features/settings/presentation/blocs/locale_bloc.dart';

import '../../support/in_memory_key_value_store.dart';

void main() {
  group('LocaleBloc', () {
    test('defaults to Locale(en) when nothing has been persisted', () {
      final bloc = LocaleBloc(store: InMemoryKeyValueStore());
      addTearDown(bloc.close);

      expect(bloc.state, const LocaleState(Locale('en')));
    });

    test('an explicit initial locale overrides the en default', () {
      final bloc = LocaleBloc(
        store: InMemoryKeyValueStore(),
        initial: const Locale('ar'),
      );
      addTearDown(bloc.close);

      expect(bloc.state, const LocaleState(Locale('ar')));
    });

    blocTest<LocaleBloc, LocaleState>(
      'selecting Arabic emits Locale(ar)',
      build: () => LocaleBloc(store: InMemoryKeyValueStore()),
      act: (bloc) => bloc.add(const LocaleChanged(Locale('ar'))),
      expect: () => const [LocaleState(Locale('ar'))],
    );

    test(
      'selecting Arabic persists the language code to the injected store',
      () async {
        final store = InMemoryKeyValueStore();
        final bloc = LocaleBloc(store: store);
        addTearDown(bloc.close);

        bloc.add(const LocaleChanged(Locale('ar')));
        await bloc.stream.first;

        expect(await store.getString(kLocalePreferenceKey), 'ar');
      },
    );

    test(
      'LocaleBloc.readPersisted reads back a previously-persisted locale',
      () async {
        final store = InMemoryKeyValueStore();
        await store.setString(kLocalePreferenceKey, 'ar');

        expect(await LocaleBloc.readPersisted(store), const Locale('ar'));
      },
    );

    test(
      'LocaleBloc.readPersisted falls back to en when nothing is stored',
      () async {
        expect(
          await LocaleBloc.readPersisted(InMemoryKeyValueStore()),
          const Locale('en'),
        );
      },
    );

    test(
      'a change also mirrors into an optionally-injected ValueNotifier<Locale> '
      '-- the seam ScripeCoachApp/AuthInterceptor read outside the widget tree',
      () async {
        final notifier = ValueNotifier<Locale>(const Locale('en'));
        addTearDown(notifier.dispose);
        final bloc = LocaleBloc(
          store: InMemoryKeyValueStore(),
          localeNotifier: notifier,
        );
        addTearDown(bloc.close);

        bloc.add(const LocaleChanged(Locale('ar')));
        await bloc.stream.first;

        expect(notifier.value, const Locale('ar'));
      },
    );

    test(
      'without an injected notifier, LocaleBloc works fine on its own '
      '(the parameter is optional -- most tests should not need one)',
      () async {
        final bloc = LocaleBloc(store: InMemoryKeyValueStore());
        addTearDown(bloc.close);

        bloc.add(const LocaleChanged(Locale('ar')));
        await bloc.stream.first;

        expect(bloc.state, const LocaleState(Locale('ar')));
      },
    );
  });
}
