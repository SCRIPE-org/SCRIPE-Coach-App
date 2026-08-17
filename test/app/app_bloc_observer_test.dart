import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/app/app_bloc_observer.dart';
import 'package:scripe_coach/core/auth/auth_event.dart';
import 'package:scripe_coach/core/observability/crash_reporter.dart';

/// Records every report instead of swallowing it, so a test can assert the
/// observer actually forwarded the error rather than only logging it.
class _RecordingCrashReporter implements CrashReporter {
  final List<Object> errors = <Object>[];
  final List<StackTrace?> stacks = <StackTrace?>[];

  @override
  Future<void> report(Object error, StackTrace? stack) async {
    errors.add(error);
    stacks.add(stack);
  }
}

/// Minimal concrete [Bloc] to hand the observer -- `onEvent`/`onError` both
/// take a real bloc instance, and constructing `AuthBloc` here would drag in
/// an API client, a vault and a purge service for no benefit.
class _ProbeBloc extends Bloc<AuthEvent, int> {
  _ProbeBloc() : super(0);
}

void main() {
  late _RecordingCrashReporter crashReporter;
  late List<String> auditLines;
  late AppBlocObserver observer;
  late _ProbeBloc bloc;

  setUp(() {
    crashReporter = _RecordingCrashReporter();
    auditLines = <String>[];
    observer = AppBlocObserver(
      crashReporter: crashReporter,
      audit: auditLines.add,
    );
    bloc = _ProbeBloc();
  });

  tearDown(() async {
    await bloc.close();
  });

  test('onError forwards the error and stack trace to the crash reporter', () {
    final error = StateError('boom');
    final stack = StackTrace.current;

    observer.onError(bloc, error, stack);

    expect(crashReporter.errors, <Object>[error]);
    expect(crashReporter.stacks, <StackTrace>[stack]);
  });

  test('onEvent logs the event type but never the event payload', () {
    // `EquatableConfig.stringify` defaults to true in debug mode, so
    // `LoginSubmitted(...).toString()` really does render both props --
    // logging the event itself would put this password in the console.
    const password = 'sup3rs3cret-pa55w0rd';
    const username = 'coach@scripe.test';
    const event = LoginSubmitted(username: username, password: password);

    // Guard the premise: if equatable ever stops stringifying props by
    // default, this test would pass for the wrong reason.
    expect(event.toString(), contains(password));

    observer.onEvent(bloc, event);

    expect(auditLines, hasLength(1));
    expect(auditLines.single, contains('LoginSubmitted'));
    expect(auditLines.single, contains('_ProbeBloc'));
    expect(auditLines.single, isNot(contains(password)));
    expect(auditLines.single, isNot(contains(username)));
  });

  test('onError audit line is redacted before it reaches the sink', () {
    observer.onError(
      bloc,
      StateError('refresh failed for Bearer abc123.def456.ghi789'),
      StackTrace.current,
    );

    expect(auditLines, hasLength(1));
    expect(auditLines.single, contains('[REDACTED]'));
    expect(auditLines.single, isNot(contains('abc123.def456.ghi789')));
  });
}
