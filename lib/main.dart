import 'package:scripe_coach/app/bootstrap.dart';

/// Entry point. Deliberately nothing but `bootstrap()` -- every ordering
/// concern (error handlers, config validation, DI, first frame) lives in
/// `bootstrap.dart`, so an added flavor entry point or an integration-test
/// harness can reuse the whole startup sequence by calling the same
/// function with a different `readConfig`.
///
/// The config factory is *not* invoked here: `AppConfig.fromEnvironment()`
/// throws on a misconfigured build, and a throw in this argument position
/// would escape before `bootstrap()`'s error handling exists. See that
/// function's doc comment.
Future<void> main() => bootstrap();
