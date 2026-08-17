import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/core/observability/app_logger.dart';
import 'package:scripe_coach/core/observability/crash_reporter.dart';

/// Where an audit line is written. Defaults to [AppLogger.log], which
/// redacts and no-ops in release builds; injectable so a test can read back
/// exactly what would have been logged.
typedef AuditSink = void Function(String line);

/// App-wide [BlocObserver]: the single audit/intent hook over every bloc in
/// the app, and the funnel that turns any bloc-level error into a crash
/// report.
///
/// ## Why `onEvent` logs `runtimeType` and never the event itself
///
/// This is the load-bearing decision in this class, not a stylistic one.
/// Every event in this app extends `Equatable`, and
/// `EquatableConfig.stringify` **defaults to `true` in debug mode** -- so
/// `'$event'` on a `LoginSubmitted` renders its `props`, which are the
/// user's username *and* plaintext password. Interpolating the event would
/// therefore write a live credential to the device console on every login
/// attempt.
///
/// `AppLogger.redact` would not save it either: that regex catches bearer
/// tokens and `"password": "..."`-shaped **JSON**, whereas equatable emits
/// `LoginSubmitted(coach@x, hunter2)` -- positional values with no field
/// names at all, which no field-name-based redactor can recognize. The only
/// safe rule is to never render the payload in the first place, so this
/// class logs the bloc and event *types* and nothing else. That is also all
/// the audit trail needs (design spec 11: *which* intents were raised, in
/// what order -- not their contents).
///
/// Everything still goes through [AppLogger.redact] before reaching the
/// sink, so an error message that happens to carry a bearer token is
/// scrubbed even when a caller injects its own [AuditSink].
class AppBlocObserver extends BlocObserver {
  AppBlocObserver({required this._crashReporter, AuditSink? audit})
    : _audit = audit ?? const AppLogger().log;

  final CrashReporter _crashReporter;
  final AuditSink _audit;

  /// The audit/intent hook. Records that an event of this type reached this
  /// bloc -- deliberately never its payload (see class doc).
  @override
  void onEvent(Bloc<dynamic, dynamic> bloc, Object? event) {
    super.onEvent(bloc, event);
    _write('event ${bloc.runtimeType} <- ${event.runtimeType}');
  }

  /// Every uncaught error raised inside any bloc lands here. Logged (for a
  /// debug build's console) *and* forwarded to the crash reporter (the only
  /// path that survives a release build, where [AppLogger] no-ops).
  ///
  /// [CrashReporter.report] is async; awaiting it is not an option inside a
  /// synchronous observer callback, so it is explicitly fire-and-forget with
  /// its own failure swallowed -- a crash reporter that itself throws must
  /// not raise a *second* uncaught error from the app's error-reporting
  /// path.
  @override
  void onError(BlocBase<dynamic> bloc, Object error, StackTrace stackTrace) {
    super.onError(bloc, error, stackTrace);
    _write('error ${bloc.runtimeType} <- $error');
    unawaited(
      _crashReporter.report(error, stackTrace).catchError((Object _) {}),
    );
  }

  void _write(String line) => _audit(AppLogger.redact(line));
}
