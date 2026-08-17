/// Crash-reporting slot. No concrete backend is wired yet -- which vendor
/// (Sentry, Firebase Crashlytics, ...) is an org decision still pending.
/// Callers should depend on this interface and get a [NoopCrashReporter]
/// injected until that decision lands.
abstract class CrashReporter {
  Future<void> report(Object error, StackTrace? stack);
}

/// Default no-op implementation. Swallows every report -- used until a
/// real crash-reporting vendor is chosen and wired in.
class NoopCrashReporter implements CrashReporter {
  const NoopCrashReporter();

  @override
  Future<void> report(Object error, StackTrace? stack) async {}
}
