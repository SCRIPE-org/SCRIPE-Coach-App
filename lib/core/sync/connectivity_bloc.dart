import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:scripe_coach/core/auth/safe_bloc.dart';

/// The only event [ConnectivityBloc] reacts to: the device's network
/// reachability flipped to [isOnline]. Raised internally by the bloc itself
/// as it listens to the injected connectivity stream (see
/// [ConnectivityBloc]'s constructor) -- nothing outside this file is
/// expected to `add` it directly, but it is public (not a private
/// `_ConnectivityChanged`) so tests can drive the bloc without needing a
/// real platform stream.
final class ConnectivityChanged extends Equatable {
  const ConnectivityChanged(this.isOnline);

  final bool isOnline;

  @override
  List<Object?> get props => [isOnline];
}

/// The two states [ConnectivityBloc] can be in. Sealed so `OutboxWorker` and
/// any future UI ("you're offline" banner) get exhaustiveness checking from
/// the compiler rather than an `is Online` check that silently does nothing
/// if a third state is ever added.
sealed class ConnectivityState extends Equatable {
  const ConnectivityState();

  @override
  List<Object?> get props => const [];
}

/// The device currently has network reachability, per the last event from
/// the injected connectivity stream.
final class Online extends ConnectivityState {
  const Online();
}

/// The device currently has no network reachability. `OutboxWorker` treats
/// this as a hard "do nothing" signal -- see that class's doc comment.
final class Offline extends ConnectivityState {
  const Offline();
}

/// Turns a platform connectivity signal into `Online`/`Offline` bloc state.
///
/// ## Why the constructor takes a `Stream<bool>` instead of talking to
/// `connectivity_plus` directly
///
/// `connectivity_plus` is a real Flutter plugin backed by platform channels;
/// wiring it in here would make this class impossible to unit-test without
/// a platform channel mock in every test file that touches sync. Instead,
/// the plugin-specific adapter (turning `connectivity_plus`'s
/// `List<ConnectivityResult>` stream into a plain `Stream<bool>`, plus
/// whatever "is this actually reachable" probe is deemed necessary) lives
/// in the composition root (Task 20), and this class only ever sees the
/// already-simplified boolean stream. That is also what makes
/// [OutboxWorker]'s tests trivial: they hand this bloc a `StreamController`
/// they control directly.
///
/// ## Initial state
///
/// There is deliberately no synchronous way to know connectivity before the
/// injected stream's first event arrives, so this bloc starts `Online`
/// optimistically ([_initial] defaults to that) rather than `Offline` --
/// an offline-first app should attempt a sync on cold start rather than
/// waiting for an explicit "yes you're online" signal that connectivity
/// plugins don't always emit promptly. Callers that know better (e.g. a
/// composition root that can read connectivity synchronously before
/// constructing this bloc) can override it via [initial].
class ConnectivityBloc
    extends SafeBloc<ConnectivityChanged, ConnectivityState> {
  ConnectivityBloc(
    Stream<bool> connectivityStream, {
    ConnectivityState? initial,
  }) : super(initial ?? const Online()) {
    on<ConnectivityChanged>((event, emit) {
      emit(event.isOnline ? const Online() : const Offline());
    });
    _subscription = connectivityStream.listen((isOnline) {
      add(ConnectivityChanged(isOnline));
    });
  }

  late final StreamSubscription<bool> _subscription;

  @override
  Future<void> close() async {
    await _subscription.cancel();
    await super.close();
  }
}
