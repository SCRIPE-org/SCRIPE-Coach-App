import 'package:flutter_bloc/flutter_bloc.dart';

/// A [Bloc] base that never lets a state update crash the app just because
/// it arrived after the bloc was closed.
///
/// ## Why this exists despite `flutter_bloc`'s own guards
///
/// Every event handler registered via `on<E>((event, emit) { ... })`
/// receives its own scoped [Emitter], and that `Emitter` already refuses to
/// forward a call once its handler has been cancelled (see `Emitter.call`
/// in `package:bloc`) -- so the common case (an in-flight handler's
/// `Emitter` racing a `close()` that happens while it awaits) is already
/// covered by the library, silently.
///
/// What is **not** covered is [BlocBase.emit] itself: it is a plain
/// instance method (`@protected`, `@visibleForTesting`) that throws a
/// `StateError` ("Cannot emit new states after calling close") the moment
/// it is invoked once the bloc's underlying state stream is closed. That
/// throw is what a bare, un-guarded call to `emit(...)` -- from anywhere
/// other than the handler-scoped `Emitter` the library hands out -- would
/// hit. [SafeBloc] closes that gap by overriding [emit] itself, so no
/// subclass, present or future, can crash a disposed screen's cleanup path
/// with an uncaught `StateError` just because a stray `emit` call landed
/// after `close()`.
///
/// Every bloc in this app extends [SafeBloc] rather than [Bloc] directly.
abstract class SafeBloc<Event, State> extends Bloc<Event, State> {
  SafeBloc(super.initialState);

  /// Emits [state], unless this bloc has already been closed -- in which
  /// case the call is silently dropped instead of throwing a
  /// [StateError]. There is nothing left listening to a closed bloc's
  /// state stream, so dropping the update is the correct outcome, not a
  /// swallowed bug.
  @override
  void emit(State state) {
    if (isClosed) return;
    // `Bloc.emit`/`BlocBase.emit` are annotated `@visibleForTesting` on top
    // of `@protected` -- a stricter combination that the analyzer reads as
    // "only the `bloc` package itself or a `test/` file may call this,"
    // even though `@protected` alone would normally permit exactly this
    // override-and-call-super pattern (it is literally the pattern the
    // package's own `onChange`/`onError`/`onTransition` doc comments show
    // for subclassing). The annotation is aimed at discouraging *bypassing*
    // the handler-scoped `Emitter` for everyday state updates -- not at
    // this base class, whose entire job is to make that same call safe to
    // reach from a subclass. Suppressed deliberately, not blindly.
    // ignore: invalid_use_of_visible_for_testing_member
    super.emit(state);
  }
}
