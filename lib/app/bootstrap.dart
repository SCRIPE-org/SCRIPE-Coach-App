import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/app/app_bloc_observer.dart';
import 'package:scripe_coach/core/config/app_config.dart';
import 'package:scripe_coach/core/di/injection.dart';
import 'package:scripe_coach/core/observability/app_logger.dart';
import 'package:scripe_coach/core/observability/crash_reporter.dart';

/// Brings the app up, in the one order the pieces actually depend on:
///
/// 1. bind to the platform;
/// 2. create the crash-reporting slot;
/// 3. install the two global error handlers against it;
/// 4. install the bloc observer;
/// 5. lock orientation to portrait;
/// 6. build the object graph (which also raises `AppStarted`);
/// 7. `runApp`.
///
/// Deliberately reads no `getIt` itself -- `configureDependencies` and
/// `buildApp` are the seam, keeping the service locator confined to
/// `lib/core/di/`.
///
/// Steps 2 and 3 are swapped relative to the task brief's listing on
/// purpose: the handlers report *through* the crash reporter, so the slot
/// has to exist before they can be written. Everything that can plausibly
/// fail -- orientation, DI, the first frame -- happens after both handlers
/// are live, which is the property that ordering exists to buy.
Future<void> bootstrap(AppConfig config) async {
  WidgetsFlutterBinding.ensureInitialized();

  // The crash-reporting slot. `NoopCrashReporter` until the vendor decision
  // (Sentry / Crashlytics / ...) lands -- swapping it is a one-line change
  // here plus the matching registration in `configureDependencies`.
  const CrashReporter crashReporter = NoopCrashReporter();
  const logger = AppLogger();

  // Synchronous framework errors (build/layout/paint).
  FlutterError.onError = (details) {
    logger.error(details.exception, details.stack);
    _report(crashReporter, details.exception, details.stack);
  };

  // Uncaught asynchronous errors that reach the engine. This is the modern
  // replacement for wrapping `runApp` in `runZonedGuarded`, which is why
  // there is no guarded zone here. Returning `true` marks the error handled
  // so the engine does not additionally dump it to the platform console.
  PlatformDispatcher.instance.onError = (error, stack) {
    logger.error(error, stack);
    _report(crashReporter, error, stack);
    return true;
  };

  // Every bloc in the app funnels its errors here, and every event through
  // the audit hook.
  Bloc.observer = AppBlocObserver(crashReporter: crashReporter);

  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  try {
    await configureDependencies(config, crashReporter: crashReporter);
  } catch (error, stackTrace) {
    // Most likely cause is `DatabaseOpener`'s `CIPHER_MISSING` hard stop --
    // a deliberate refusal to run without encryption at rest, not a bug to
    // paper over. Reported explicitly (the handlers above do not see a
    // failure on this awaited path) and rethrown: there is no safe degraded
    // mode to fall back to.
    logger.error(error, stackTrace);
    await crashReporter.report(error, stackTrace);
    rethrow;
  }

  runApp(buildApp());
}

/// Fire-and-forget crash report. A reporter that throws must not raise a
/// second uncaught error from inside the app's own error-handling path.
void _report(CrashReporter reporter, Object error, StackTrace? stack) {
  unawaited(reporter.report(error, stack).catchError((Object _) {}));
}
