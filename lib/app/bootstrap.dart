import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:scripe_coach/app/app_bloc_observer.dart';
import 'package:scripe_coach/app/bootstrap_error_view.dart';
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
/// 6. read + validate the flavor config, then build the object graph
///    (which also raises `AppStarted`);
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
///
/// ## If step 6 (DI) itself fails
///
/// Most plausibly `DatabaseOpener`'s `CIPHER_MISSING` hard stop (Task 8) --
/// a deliberate refusal to run without encryption at rest. That failure
/// happens *before* `runApp` is ever called, i.e. before any widget --
/// including `SplashView` -- exists to catch it; "have the splash screen
/// show an error state" (Task 20's forward note) is not reachable from
/// inside the widget tree for a failure at this point, so the catch and the
/// fallback UI both have to live here instead. `configureDependencies`'
/// failure is still logged and reported exactly as before; the only change
/// is what happens after -- see the `catch` block below.
///
/// ## Why the config arrives as a factory rather than a value
///
/// `AppConfig.fromEnvironment()` now fails closed on a misconfigured build
/// (empty `API_BASE_URL`, or a `--flavor` that disagrees with the
/// `FLAVOR` dart-define). Taking a built `AppConfig` would have meant
/// `main()` evaluating that factory in the argument position -- *outside*
/// this function, before the error handlers below are installed and before
/// the `try` that renders [BootstrapErrorView] exists. The throw would
/// escape `main` and crash to a blank screen: precisely the failure mode
/// the catch block was added to eliminate. Passing the factory moves the
/// evaluation inside the guarded region, so a misconfigured build gets the
/// same legible screen a `CIPHER_MISSING` one does.
Future<void> bootstrap({
  AppConfig Function() readConfig = AppConfig.fromEnvironment,
}) async {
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
    await configureDependencies(readConfig(), crashReporter: crashReporter);
  } catch (error, stackTrace) {
    // A deliberate hard stop (see the class doc comment above), not a bug
    // to paper over -- reported explicitly, since the handlers installed
    // above do not see a failure on this awaited path. What changed from
    // an earlier version of this function: this used to `rethrow`, which
    // left nothing on screen (`runApp` is never reached, so there is no
    // widget tree at all) -- a crash to a blank screen. There is still no
    // safe degraded mode to fall back to and nothing past this point may
    // run, but the person holding the device is owed a legible screen
    // instead of nothing, so a self-contained, DI-free fallback is run in
    // its place.
    logger.error(error, stackTrace);
    await crashReporter.report(error, stackTrace);
    runApp(const BootstrapErrorView());
    return;
  }

  runApp(buildApp());
}

/// Fire-and-forget crash report. A reporter that throws must not raise a
/// second uncaught error from inside the app's own error-handling path.
void _report(CrashReporter reporter, Object error, StackTrace? stack) {
  unawaited(reporter.report(error, stack).catchError((Object _) {}));
}
