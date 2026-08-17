import 'dart:async';

/// Local, on-device inactivity lock -- **not** a backend session state.
/// See design spec 9.2 ("Inactivity lock (two tiers)") and the `AuthBloc`
/// doc comment's explicit note that this is a separate concern layered on
/// top of an `Authenticated` session (recoverable via quick re-auth), not
/// a sixth `AuthBloc` branch.
///
/// Two independent one-shot thresholds, both measured from the same "last
/// touch" instant:
/// - [lockAfter] (default 5 min): fires [onLock] once -- the UI tier,
///   shows a lock screen recoverable via a quick re-auth.
/// - [reauthAfter] (default 15 min): fires [onReauthRequired] once -- the
///   device has been idle long enough that a quick unlock is no longer
///   considered sufficient and a full re-authentication is required.
///
/// ## Testability -- no real `Timer`/`DateTime.now()` in the tested core
///
/// The actual decision logic -- "has enough idle time elapsed to fire this
/// callback, and have we already fired it for this idle period" -- lives
/// entirely in [checkIdle]. [checkIdle] reads elapsed time exclusively
/// through the injected [now] clock and does not itself touch a real
/// `Timer` or `DateTime.now()`. Unit tests construct this service with a
/// fake [now], call [touch]/[checkIdle] directly, and assert on the
/// callbacks -- "fires at exactly 5 minutes, not before" is deterministic
/// and needs zero real wall-clock waiting.
///
/// A private `Timer.periodic` drives [checkIdle] automatically once a
/// second so a constructed [InactivityService] is self-contained in normal
/// (non-test) use -- nothing else needs to remember to poll it. That timer
/// is deliberately kept out of the tested code path: tests never wait for
/// it and always call [dispose] (in `tearDown`) to cancel it, so it plays
/// no part in what the tests actually verify.
class InactivityService {
  // Initializing formal with a private field name for `now` -- same
  // pattern as `OutboxWorker`'s constructor (see that class's doc
  // comment): Dart exposes this as the underscore-stripped named
  // parameter `now`, which is what lets callers (including every test in
  // inactivity_service_test.dart) construct this with `now: fakeClock`
  // without this class needing to expose the field itself.
  InactivityService({
    required this.lockAfter,
    required this.reauthAfter,
    required this.onLock,
    required this.onReauthRequired,
    this._now = DateTime.now,
  }) : assert(
         reauthAfter > lockAfter,
         'reauthAfter must be strictly after lockAfter',
       ) {
    _lastActivity = _now();
    _pollTimer = Timer.periodic(_pollInterval, (_) => checkIdle());
  }

  /// How long the device may sit idle before [onLock] fires.
  final Duration lockAfter;

  /// How long the device may sit idle before [onReauthRequired] fires.
  final Duration reauthAfter;

  /// Called exactly once per idle period, the moment elapsed idle time
  /// reaches [lockAfter].
  final void Function() onLock;

  /// Called exactly once per idle period, the moment elapsed idle time
  /// reaches [reauthAfter].
  final void Function() onReauthRequired;

  final DateTime Function() _now;

  /// How often the internal auto-driver polls [checkIdle] in production.
  /// Bounds worst-case fire latency to this value. Irrelevant to unit
  /// tests, which call [checkIdle] directly and never wait on this timer.
  static const _pollInterval = Duration(seconds: 1);

  late DateTime _lastActivity;
  Timer? _pollTimer;
  bool _lockFired = false;
  bool _reauthFired = false;

  /// Call on every user interaction (tap, scroll, keystroke, ...). Resets
  /// the idle clock to zero and re-arms both thresholds so a subsequent
  /// idle period can fire [onLock]/[onReauthRequired] again.
  void touch() {
    _lastActivity = _now();
    _lockFired = false;
    _reauthFired = false;
  }

  /// Pure evaluation step: compares elapsed idle time (via the injected
  /// [now] clock) against both thresholds and fires whichever callbacks
  /// have newly crossed their threshold since the last [touch]. Idempotent
  /// -- calling it repeatedly without an intervening [touch] fires each
  /// callback at most once per idle period. Both thresholds are checked
  /// independently (not else-if): if idle time jumps past both
  /// [lockAfter] and [reauthAfter] between polls, both callbacks fire in
  /// the same call.
  ///
  /// Public specifically so tests can drive it directly with an injected
  /// clock, bypassing the real-time internal poll timer entirely -- see
  /// class doc comment. Also safe for a caller (e.g. an app-lifecycle
  /// hook) to invoke directly on top of the automatic polling; it has no
  /// side effect beyond the callbacks it's documented to fire.
  void checkIdle() {
    final elapsed = _now().difference(_lastActivity);

    if (!_lockFired && elapsed >= lockAfter) {
      _lockFired = true;
      onLock();
    }

    if (!_reauthFired && elapsed >= reauthAfter) {
      _reauthFired = true;
      onReauthRequired();
    }
  }

  /// Cancels the internal auto-poll timer. Callers -- and every test --
  /// must call this once the service is no longer needed; otherwise the
  /// periodic timer keeps firing (and, in a test process, keeps the
  /// isolate alive) indefinitely.
  void dispose() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }
}
