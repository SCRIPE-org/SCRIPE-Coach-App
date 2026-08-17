import 'package:scripe_coach/app/bootstrap.dart';
import 'package:scripe_coach/core/config/app_config.dart';

/// Entry point. Deliberately nothing but the flavor config plus
/// `bootstrap()` -- every ordering concern (error handlers, DI, first
/// frame) lives in `bootstrap.dart`, so an added flavor entry point or an
/// integration-test harness can reuse the whole startup sequence by calling
/// the same function with a different [AppConfig].
Future<void> main() => bootstrap(AppConfig.fromEnvironment());
