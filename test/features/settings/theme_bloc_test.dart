import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/features/settings/presentation/blocs/theme_bloc.dart';

import '../../support/in_memory_key_value_store.dart';

void main() {
  group('ThemeBloc', () {
    test('defaults to ThemeMode.system when nothing has been persisted', () {
      final bloc = ThemeBloc(store: InMemoryKeyValueStore());
      addTearDown(bloc.close);

      expect(bloc.state, const ThemeState(ThemeMode.system));
    });

    test('an explicit initial theme mode overrides the system default', () {
      final bloc = ThemeBloc(
        store: InMemoryKeyValueStore(),
        initial: ThemeMode.dark,
      );
      addTearDown(bloc.close);

      expect(bloc.state, const ThemeState(ThemeMode.dark));
    });

    blocTest<ThemeBloc, ThemeState>(
      'selecting dark mode emits ThemeMode.dark',
      build: () => ThemeBloc(store: InMemoryKeyValueStore()),
      act: (bloc) => bloc.add(const ThemeModeChanged(ThemeMode.dark)),
      expect: () => const [ThemeState(ThemeMode.dark)],
    );

    test(
      'selecting light mode persists its name to the injected store',
      () async {
        final store = InMemoryKeyValueStore();
        final bloc = ThemeBloc(store: store);
        addTearDown(bloc.close);

        bloc.add(const ThemeModeChanged(ThemeMode.light));
        await bloc.stream.first;

        expect(await store.getString(kThemeModePreferenceKey), 'light');
      },
    );

    test(
      'ThemeBloc.readPersisted reads back a previously-persisted mode',
      () async {
        final store = InMemoryKeyValueStore();
        await store.setString(kThemeModePreferenceKey, 'dark');

        expect(await ThemeBloc.readPersisted(store), ThemeMode.dark);
      },
    );

    test(
      'ThemeBloc.readPersisted falls back to system when nothing is stored',
      () async {
        expect(
          await ThemeBloc.readPersisted(InMemoryKeyValueStore()),
          ThemeMode.system,
        );
      },
    );

    test('ThemeBloc.readPersisted falls back to system for an unrecognized '
        'stored value', () async {
      final store = InMemoryKeyValueStore();
      await store.setString(kThemeModePreferenceKey, 'not-a-real-mode');

      expect(await ThemeBloc.readPersisted(store), ThemeMode.system);
    });
  });
}
