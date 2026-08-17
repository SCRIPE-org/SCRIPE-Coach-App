import 'dart:async';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:scripe_coach/app/scripe_coach_app.dart';
import 'package:scripe_coach/core/auth/auth_bloc.dart';
import 'package:scripe_coach/core/auth/auth_event.dart';
import 'package:scripe_coach/core/auth/auth_state.dart';
import 'package:scripe_coach/core/auth/auth_token_refresher.dart';
import 'package:scripe_coach/core/auth/token_vault.dart';
import 'package:scripe_coach/core/config/app_config.dart';
import 'package:scripe_coach/core/db/app_database.dart';
import 'package:scripe_coach/core/db/database_opener.dart';
import 'package:scripe_coach/core/db/purge_service.dart';
import 'package:scripe_coach/core/device/inactivity_service.dart';
import 'package:scripe_coach/core/device/screen_privacy.dart';
import 'package:scripe_coach/core/network/api_client.dart';
import 'package:scripe_coach/core/network/auth_interceptor.dart';
import 'package:scripe_coach/core/network/refresh_interceptor.dart';
import 'package:scripe_coach/core/network/retry_interceptor.dart';
import 'package:scripe_coach/core/observability/app_logger.dart';
import 'package:scripe_coach/core/observability/crash_reporter.dart';
import 'package:scripe_coach/core/router/app_router.dart';
import 'package:scripe_coach/core/router/auth_redirect.dart';
import 'package:scripe_coach/core/storage/key_value_store.dart';
import 'package:scripe_coach/core/sync/connectivity_bloc.dart';
import 'package:scripe_coach/core/sync/offline_lease.dart';
import 'package:scripe_coach/core/sync/outbox_repository.dart';
import 'package:scripe_coach/core/sync/outbox_worker.dart';
import 'package:scripe_coach/core/sync/sync_service.dart';
import 'package:scripe_coach/features/auth/data/auth_api.dart';
import 'package:scripe_coach/features/auth/data/http_auth_token_refresher.dart';
import 'package:scripe_coach/features/settings/presentation/blocs/locale_bloc.dart';
import 'package:scripe_coach/features/settings/presentation/blocs/theme_bloc.dart';

/// The app's service locator. **This file is the only place it is ever
/// touched.** Everything else in the app receives its dependencies through
/// constructor injection -- per the project's Global Constraints, `getIt` is
/// a composition-root tool, not an ambient global for widgets and blocs to
/// reach into.
final GetIt getIt = GetIt.instance;

/// How long the device may sit idle before the local lock screen appears
/// (design spec 9.2, tier 1).
const Duration kInactivityLockAfter = Duration(minutes: 5);

/// How long the device may sit idle before a quick unlock is no longer
/// enough and a full re-authentication is forced (design spec 9.2, tier 2).
const Duration kInactivityReauthAfter = Duration(minutes: 15);

/// Builds and registers the entire object graph.
///
/// Async because three registrations genuinely cannot be produced
/// synchronously: the database encryption key (a secure-storage read), the
/// application support directory (`path_provider`), and the resulting
/// encrypted [AppDatabase]. Everything downstream of those is registered as
/// a lazy singleton.
///
/// [crashReporter] is passed in rather than constructed here because
/// `bootstrap()` must install `FlutterError.onError` /
/// `PlatformDispatcher.onError` against it *before* calling this function --
/// a failure inside DI (a database that will not open under a cipher, say)
/// is exactly the kind of launch-time error that has to be reportable.
Future<void> configureDependencies(
  AppConfig config, {
  CrashReporter crashReporter = const NoopCrashReporter(),
}) async {
  const logger = AppLogger();

  getIt
    ..registerSingleton<AppConfig>(config)
    ..registerSingleton<AppLogger>(logger)
    ..registerSingleton<CrashReporter>(crashReporter);

  // --- Secure storage -------------------------------------------------
  //
  // Task 7's forward note, and the single most consequential line in this
  // file: the storage handed to `TokenVault` MUST come from
  // `TokenVault.createStorage()`, never a bare `FlutterSecureStorage()`.
  // The factory is what applies `KeychainAccessibility
  // .first_unlock_this_device` on iOS and `resetOnError: false` on Android.
  // A bare constructor silently falls back to the package default
  // (`KeychainAccessibility.unlocked`), under which the Keychain entry is
  // unreadable while the phone is locked -- which breaks background token
  // refresh on a locked device, silently, only on real hardware, and only
  // for users who lock their phone. Nothing in a unit test would catch it.
  //
  // Shared with `OfflineLease`, which is documented as "TokenVault-adjacent"
  // storage: same instance, same platform options, its own key namespace.
  final secureStorage = TokenVault.createStorage();
  getIt
    ..registerSingleton<FlutterSecureStorage>(secureStorage)
    ..registerLazySingleton<TokenVault>(() => TokenVault(secureStorage))
    ..registerLazySingleton<OfflineLease>(() => OfflineLease(secureStorage))
    ..registerLazySingleton<ScreenPrivacy>(ScreenPrivacy.new);

  // --- Preferences (locale/theme) --------------------------------------
  //
  // `KeyValueStore` is registered first: both blocs below need an awaited
  // persisted-value read before they can pick their initial state -- the
  // same reasoning the connectivity block below applies to its own
  // `initial:` (an awaited `checkConnectivity()` read), so the first frame
  // already renders in the right locale/theme instead of flashing the
  // default and then jumping.
  final keyValueStore = SharedPreferencesKeyValueStore();
  getIt.registerSingleton<KeyValueStore>(keyValueStore);

  final initialLocale = await LocaleBloc.readPersisted(keyValueStore);
  final initialThemeMode = await ThemeBloc.readPersisted(keyValueStore);

  // A plain `ValueNotifier<Locale>`, seeded with whatever locale was
  // persisted. This is the seam `ScripeCoachApp`'s own `locale` doc comment
  // documents: `LocaleBloc` (registered just below, via its
  // `localeNotifier` constructor parameter) drives it, so neither of this
  // notifier's two consumers has to change --
  //   - `ScripeCoachApp` rebuilds `MaterialApp.router` off it;
  //   - `AuthInterceptor.localeTag` reads it per request, which is exactly
  //     the "user can switch locale mid-session" behaviour that interceptor
  //     documents but could not have until something drove this value.
  final locale = ValueNotifier<Locale>(initialLocale);
  getIt.registerSingleton<ValueNotifier<Locale>>(
    locale,
    dispose: (notifier) => notifier.dispose(),
  );

  getIt
    ..registerLazySingleton<LocaleBloc>(
      () => LocaleBloc(
        store: keyValueStore,
        initial: initialLocale,
        localeNotifier: locale,
      ),
      dispose: (bloc) => bloc.close(),
    )
    ..registerLazySingleton<ThemeBloc>(
      () => ThemeBloc(store: keyValueStore, initial: initialThemeMode),
      dispose: (bloc) => bloc.close(),
    );

  // --- Encrypted local database ---------------------------------------
  //
  // `PurgeService.dbFileName` is reused rather than re-spelled: purge
  // deletes `<support dir>/coach.db`, so the database has to be opened at
  // exactly that path or a crypto-shred would leave the real file behind.
  final dbKey = await getIt<TokenVault>().obtainDbKey();
  final supportDirectory = await getApplicationSupportDirectory();
  final database = await DatabaseOpener.open(
    dbKey: dbKey,
    probe: const RealCipherProbe(),
    file: File('${supportDirectory.path}/${PurgeService.dbFileName}'),
  );

  getIt
    ..registerSingleton<AppDatabase>(database, dispose: (db) => db.close())
    ..registerLazySingleton<PurgeService>(
      () => PurgeService(
        vault: getIt<TokenVault>(),
        dbDirectory: getApplicationSupportDirectory,
        closeDatabase: () => getIt<AppDatabase>().close(),
      ),
    )
    ..registerLazySingleton<OutboxRepository>(
      () => OutboxRepository(getIt<AppDatabase>()),
    );

  // --- Network --------------------------------------------------------
  //
  // Two *bare* `Dio` instances, deliberately carrying no interceptors at
  // all. `AuthTokenRefresher` and `RefreshInterceptor` both document why
  // this is mandatory rather than tidy: routing either the refresh call or
  // the replay back through the main client re-enters `RefreshInterceptor`'s
  // `QueuedInterceptor` error queue, which only advances when the active
  // handler completes -- and the active handler is the one awaiting that
  // very call. It would deadlock the request permanently.
  //
  // DECISION (Task 12's forward note, left open there): `RetryInterceptor`
  // is attached to **neither** of these. Reasoning per client:
  //
  //   - `_refreshDio` -- would be a literal no-op. `RetryInterceptor` only
  //     ever retries `GET`/`HEAD`, and the refresh call is a `POST`
  //     (`/auth/user/refresh`), so the interceptor would pass it through
  //     untouched 100% of the time. Attaching it would only mislead a future
  //     reader into believing refresh is retried when it is not.
  //
  //   - `_replayDio` -- would function, but is actively harmful. The replay
  //     is awaited *inside* `RefreshInterceptor.onError`, which holds the
  //     main client's error-queue slot for its entire duration. Retry adds
  //     up to ~2.8s of backoff sleeping (400ms * 2^n + jitter, 3 retries)
  //     plus up to four more round trips against a 30s `receiveTimeout` --
  //     roughly two minutes, worst case, during which *every other 401 in
  //     the same burst is blocked behind it*. Degrading exactly the
  //     concurrent-401 burst that Task 11's two guards exist to survive, in
  //     order to retry a request the caller can retry itself, is a bad
  //     trade.
  //
  // This upholds the gap `RetryInterceptor`'s own doc comment already
  // recorded as known and accepted ("a 5xx on a replayed request is never
  // seen by this interceptor"), now with a second, stronger reason than the
  // registration-order one stated there. Consequence, stated plainly: a
  // transient 5xx on a *replayed* request surfaces to the caller instead of
  // being retried. That is the intended behaviour, not an oversight.
  // A fresh `BaseOptions` per client, not one shared instance: `Dio` holds
  // the object by reference and exposes it as mutable `dio.options`, so
  // sharing one would let a future change to either client's defaults
  // silently alter the other's.
  final refreshDio = Dio(_bareOptions(config));
  final replayDio = Dio(_bareOptions(config));

  getIt
    ..registerLazySingleton<AuthTokenRefresher>(
      () => HttpAuthTokenRefresher(dio: refreshDio, vault: getIt<TokenVault>()),
    )
    // A true singleton -- `registerLazySingleton`, never `registerFactory`.
    // Task 11's forward note: `RefreshInterceptor._inFlight` (the
    // single-flight guard) is *per-instance* state. A second `ApiClient`
    // would carry a second `RefreshInterceptor` with its own empty
    // `_inFlight`, so two concurrent 401s across the two instances would
    // each start their own refresh. On this backend -- which rotates and
    // revokes refresh tokens with zero grace period -- the second one comes
    // back `SESSION_REVOKED` and hard-logs out a working coach. get_it
    // caches a lazy singleton after first resolution, so exactly one
    // instance (and therefore exactly one `_inFlight`) exists app-wide.
    ..registerLazySingleton<ApiClient>(() {
      final authInterceptor = AuthInterceptor(
        getIt<TokenVault>(),
        localeTag: () => locale.value.languageCode,
      );
      final refreshInterceptor = RefreshInterceptor(
        vault: getIt<TokenVault>(),
        refresher: getIt<AuthTokenRefresher>(),
        replayClient: replayDio,
        // Resolved lazily *inside* the callback, which is what unties the
        // apparent cycle here: ApiClient -> RefreshInterceptor -> AuthBloc
        // -> AuthApi -> ApiClient. Nothing resolves `AuthBloc` at
        // construction time; this closure only runs when a real 401 has
        // already exhausted its refresh, by which point the whole graph is
        // long since built.
        onSessionExpired: () => getIt<AuthBloc>().add(const SessionExpired()),
        // The §9.4 crypto-shred trigger, wired the same lazy way and for
        // the same reason. Before this existed nothing in `lib/` ever
        // dispatched `AccountDeactivated`, so `AuthBloc`'s purge handler --
        // and with it edge case §20.7 ("AUTH_ACCOUNT_DEACTIVATED -> logout
        // + full crypto-shred") -- was reachable only from tests.
        onAccountDeactivated: () =>
            getIt<AuthBloc>().add(const AccountDeactivated()),
      );

      // Chain order is load-bearing: Auth -> Refresh -> Retry -> logger.
      // `AuthInterceptor` must be first because it stamps the access token
      // that `RefreshInterceptor`'s staleness guard compares against;
      // `RetryInterceptor` must follow `RefreshInterceptor` because dio
      // walks `onError` in registration order.
      final client = ApiClient(
        baseUrl: config.apiBaseUrl,
        interceptors: [authInterceptor, refreshInterceptor],
      );
      client.dio.interceptors.add(RetryInterceptor(dio: client.dio));
      if (!kReleaseMode) {
        client.dio.interceptors.add(const _RedactingLogInterceptor(logger));
      }
      return client;
    })
    ..registerLazySingleton<AuthApi>(() => AuthApi(getIt<ApiClient>()))
    ..registerLazySingleton<AuthBloc>(
      () => AuthBloc(
        authApi: getIt<AuthApi>(),
        tokenVault: getIt<TokenVault>(),
        purgeService: getIt<PurgeService>(),
        // Task 21's fix round: the offline-lease-expiry check moved into
        // AuthBloc._onAppStarted itself (was previously a separate,
        // independently-raceable check in SplashView) -- see that
        // handler's doc comment for why.
        offlineLease: getIt<OfflineLease>(),
      ),
      dispose: (bloc) => bloc.close(),
    );

  // --- Connectivity + sync --------------------------------------------
  //
  // The plugin-specific adapter `ConnectivityBloc`'s doc comment asks the
  // composition root to own: `List<ConnectivityResult>` -> `bool`. An empty
  // list reports offline (`any` over an empty list is `false`), which is the
  // correct reading of "no interfaces at all".
  //
  // The bloc's initial state is seeded from a real `checkConnectivity()`
  // read rather than left at its optimistic `Online` default -- also
  // something its doc invites the composition root to do. Falls back to that
  // default if the probe itself fails, since a plugin error says nothing
  // about actual reachability.
  final connectivity = Connectivity();
  ConnectivityState initialConnectivity = const Online();
  try {
    final results = await connectivity.checkConnectivity();
    initialConnectivity = _isOnline(results) ? const Online() : const Offline();
  } catch (error, stackTrace) {
    logger.error(error, stackTrace);
  }

  getIt
    ..registerLazySingleton<ConnectivityBloc>(
      () => ConnectivityBloc(
        connectivity.onConnectivityChanged.map(_isOnline),
        initial: initialConnectivity,
      ),
      dispose: (bloc) => bloc.close(),
    )
    ..registerLazySingleton<SyncService>(NoopSyncService.new)
    ..registerLazySingleton<OutboxWorker>(
      () => OutboxWorker(
        outboxRepository: getIt<OutboxRepository>(),
        syncService: getIt<SyncService>(),
        connectivityBloc: getIt<ConnectivityBloc>(),
      ),
      dispose: (worker) => worker.dispose(),
    );

  // --- Router + local inactivity lock ---------------------------------
  //
  // Task 19's forward note lands here. `authRedirect` deliberately does not
  // route to `/locked`: "is this session valid" and "has this valid session
  // gone idle" are two independent questions, and `InactivityService` is a
  // plain callback service with no `Stream`/`Listenable` for
  // `refreshListenable` to observe anyway.
  //
  // So the lock is driven imperatively instead: `onLock` calls
  // `GoRouter.go` directly -- `go` is an instance method needing no
  // `BuildContext`, so the composition root can call it without reaching
  // into the widget tree. Both callbacks first check that a session is
  // actually established; an idle timer that fires while the user sits on
  // the login screen must not try to lock anything.
  //
  // Layering, deliberately, is that `authRedirect` still wins: it runs on
  // every navigation including this one, so if the session died while the
  // device was idle, the `go('/locked')` is immediately re-redirected to
  // `/login`. The narrow lock never overrides the auth authority.
  // The Settings screen's About row. Read once, here, instead of from
  // `SettingsViewBody.build` -- a `FutureBuilder(future:
  // PackageInfo.fromPlatform())` inside `build` re-invokes the platform
  // channel on every rebuild, and that screen rebuilds on every locale and
  // theme change. Deliberately non-fatal: a version string is cosmetic, and
  // hard-stopping the whole app on `BootstrapErrorView` because
  // `package_info_plus` failed would be wildly out of proportion. A null
  // simply renders the About row without a subtitle.
  String? appVersion;
  try {
    appVersion = (await PackageInfo.fromPlatform()).version;
  } catch (error, stackTrace) {
    logger.error(error, stackTrace);
  }

  getIt
    ..registerLazySingleton<GoRouter>(
      () => appRouter(getIt<AuthBloc>(), appVersion: appVersion),
      dispose: (router) => router.dispose(),
    )
    ..registerLazySingleton<InactivityService>(
      () => InactivityService(
        lockAfter: kInactivityLockAfter,
        reauthAfter: kInactivityReauthAfter,
        onLock: () {
          if (getIt<AuthBloc>().state is! Authenticated) return;
          getIt<GoRouter>().go(lockedPath);
        },
        // Tier 2 is a real logout, not just a stricter lock screen:
        // `LogoutRequested` is the only event that actually clears the
        // vault. `SessionExpired` would be wrong here -- its contract is
        // "tokens were *already* cleared upstream", so raising it would
        // leave a live refresh token on disk while the UI claimed to be
        // logged out.
        onReauthRequired: () {
          if (getIt<AuthBloc>().state is! Authenticated) return;
          getIt<AuthBloc>().add(const LogoutRequested());
        },
      ),
      dispose: (service) => service.dispose(),
    )
    // --- Offline lease renewal (Task 17's forward note) ----------------
    ..registerLazySingleton<_SessionLeaseRenewer>(
      () => _SessionLeaseRenewer(
        authBloc: getIt<AuthBloc>(),
        lease: getIt<OfflineLease>(),
        logger: logger,
        crashReporter: getIt<CrashReporter>(),
      ),
      dispose: (renewer) => renewer.dispose(),
    );

  // Force-construct the registrations whose entire purpose *is* a live
  // subscription or timer. A lazy singleton nobody resolves never runs, and
  // "the outbox drains on reconnect" / "the app locks after 5 idle minutes"
  // / "the offline lease is renewed at login" must not depend on some screen
  // happening to ask for them later.
  getIt<ConnectivityBloc>();
  getIt<OutboxWorker>();
  getIt<InactivityService>();
  getIt<_SessionLeaseRenewer>();

  // `OutboxWorker`'s only automatic trigger is a *transition* to `Online` on
  // the connectivity bloc's stream. A cold start that is already online
  // therefore never fires one -- the bloc's seeded initial state is not a
  // stream event -- and anything queued in a previous session would sit
  // there until the network happened to flap. So the startup drain is kicked
  // explicitly, which is one of the call sites `drain()` is documented as
  // being public for. Unawaited deliberately: launch must not block on it,
  // and the method already contains its own catch-all.
  unawaited(getIt<OutboxWorker>().drain());

  // App launch: resolve whatever session is already on disk, which is what
  // moves the router off `/splash`. Raised here, alongside the other
  // bring-the-graph-to-life steps, rather than from the splash screen so the
  // shell is functional before Task 21 builds that screen. The handler is a
  // pure vault read, so Task 21 raising it again from the splash screen is
  // idempotent and harmless.
  getIt<AuthBloc>().add(const AppStarted());
}

/// Builds the root widget from the registered graph.
///
/// Lives here rather than in `bootstrap.dart` so that `getIt` is read only
/// inside `lib/core/di/` -- the letter of the project's Global Constraint,
/// not just its spirit. `bootstrap()` calls this and never touches the
/// service locator itself.
ScripeCoachApp buildApp() => ScripeCoachApp(
  authBloc: getIt<AuthBloc>(),
  connectivityBloc: getIt<ConnectivityBloc>(),
  localeBloc: getIt<LocaleBloc>(),
  themeBloc: getIt<ThemeBloc>(),
  router: getIt<GoRouter>(),
  locale: getIt<ValueNotifier<Locale>>(),
  onUserActivity: getIt<InactivityService>().touch,
);

/// Options for the two *bare* `Dio` clients. Mirrors `ApiClient`'s own
/// timeouts so a refresh or replay is not held to a different budget than
/// the request that triggered it.
BaseOptions _bareOptions(AppConfig config) => BaseOptions(
  baseUrl: config.apiBaseUrl,
  connectTimeout: const Duration(seconds: 10),
  receiveTimeout: const Duration(seconds: 30),
  sendTimeout: const Duration(seconds: 60),
);

/// `List<ConnectivityResult>` -> "is there any usable interface". An empty
/// list, and a list containing only [ConnectivityResult.none], both mean
/// offline.
bool _isOnline(List<ConnectivityResult> results) =>
    results.any((result) => result != ConnectivityResult.none);

/// Establishes the offline lease at session establishment -- Task 17's
/// forward note.
///
/// ## Why this is not "renew on every `Authenticated`"
///
/// `OfflineLease.check()` reports "never renewed" as [LeaseStatus.active] by
/// design, so that a fresh login does not immediately self-destruct before
/// its first renew. That safety property only holds if a renew genuinely
/// happens at session establishment, which is what this class guarantees --
/// not deferred to "whenever the next sync happens".
///
/// But it must fire on session establishment *only*, and `AuthBloc` reaches
/// [Authenticated] two different ways:
///
///   - `AppStarted` restoring a session from `TokenVault` at cold start
///     (`AuthUnknown` -> `Authenticated`). **No server was contacted.**
///   - a login or 2FA verify succeeding (`Authenticating` ->
///     `Authenticated`). A server round trip demonstrably happened.
///
/// Renewing on the first would break the containment this lease exists to
/// provide: an offline device could extend its own offline window
/// indefinitely just by restarting the app, which is precisely the "no news
/// is good news" assumption `OfflineLease`'s doc comment rejects. So the
/// transition's *origin* is checked, and only a server-verified one renews.
class _SessionLeaseRenewer {
  _SessionLeaseRenewer({
    required AuthBloc authBloc,
    required this._lease,
    required this._logger,
    required this._crashReporter,
  }) : _previous = authBloc.state {
    _subscription = authBloc.stream.listen(_onAuthState);
  }

  final OfflineLease _lease;
  final AppLogger _logger;
  final CrashReporter _crashReporter;

  AuthState _previous;
  late final StreamSubscription<AuthState> _subscription;

  Future<void> _onAuthState(AuthState next) async {
    final serverVerified = _previous is Authenticating;
    _previous = next;
    if (next is! Authenticated || !serverVerified) return;

    try {
      await _lease.renewWithDefaultHorizon(DateTime.now());
    } catch (error, stackTrace) {
      // A lease that fails to persist leaves the device on the "never
      // renewed" branch of `OfflineLease.check()` -- i.e. an unbounded
      // offline window. Surfaced loudly rather than swallowed, but not
      // fatal here: the real lease-issuing sync endpoint (Phase 2D) is
      // where a failed renewal should be able to refuse the session.
      _logger.error(error, stackTrace);
      unawaited(
        _crashReporter.report(error, stackTrace).catchError((Object _) {}),
      );
    }
  }

  void dispose() => unawaited(_subscription.cancel());
}

/// Debug-only request/response tracing.
///
/// Deliberately **not** dio's own `LogInterceptor`: that one dumps full
/// headers and bodies, which on this app means writing
/// `Authorization: Bearer <token>` and raw login payloads to the device
/// console. Even routed
/// through [AppLogger.redact] that would be a poor bet -- this logs only
/// method, path and status, so there is no payload to leak in the first
/// place.
///
/// The URI *path* is logged, never the full URI: query strings can carry
/// identifiers, and this app handles youth-sports data. Only attached at all
/// when `!kReleaseMode` (belt and braces -- [AppLogger] also no-ops in
/// release).
class _RedactingLogInterceptor extends Interceptor {
  const _RedactingLogInterceptor(this._logger);

  final AppLogger _logger;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    _logger.log('--> ${options.method} ${options.uri.path}');
    handler.next(options);
  }

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    final request = response.requestOptions;
    _logger.log(
      '<-- ${response.statusCode} ${request.method} ${request.uri.path}',
    );
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final request = err.requestOptions;
    final status = err.response?.statusCode?.toString() ?? '-';
    _logger.log(
      '<-- ${err.type.name} $status ${request.method} ${request.uri.path}',
    );
    handler.next(err);
  }
}
