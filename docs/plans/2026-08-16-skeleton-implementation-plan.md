# SCRIPE Coach App Skeleton — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> **STATUS: NOT APPROVED FOR EXECUTION YET. Do not implement until the user says go.**

**Goal:** Production-grade Flutter skeleton for the SCRIPE Coach App — full core foundation (network, auth, offline, device security, theming, l10n, error handling) with minimal placeholder screens, per the design spec.

**Architecture:** Five-layer contract per Football Intelligence Blueprint §22 (Presentation / Application / Domain / Data / Infrastructure), feature-first folders, Bloc everywhere, mutation-only use-case commands owning atomic domain+outbox writes, encrypted drift store, two-guard token refresh. Spec: `docs/architecture/2026-08-16-coach-app-architecture-design.md` (this repo — read it first, it is the authority for every task).

**Tech Stack:** Flutter stable (≥3.32) / Dart ≥3.8, flutter_bloc + bloc_concurrency, dio 5.11, drift + sqlite3 (SQLite3MultipleCiphers build hooks), flutter_secure_storage 11, go_router 17.5, gen-l10n (ar/en), get_it (composition root only), json_serializable, bloc_test + mocktail.

## Global Constraints

- App id `com.scripe.coach` (+`.dev`/`.stg` per flavor), org `com.scripe`, project `scripe_coach`, Android+iOS only.
- Zero secrets in app or repo. `env/dev.json|stg.json|prod.json` gitignored; `env/example.json` committed. `--dart-define-from-file` carries base URL + flags only.
- No AI-tool references in any commit message, comment, or doc.
- Blocs never import dio or drift. Mutations only via `MutationCommand`. Constructor injection everywhere; `get_it` only in `lib/core/di/`.
- Every user-facing string in ARB (ar+en); every plural carries all six ICU categories; Western digits (0–9) both locales; switches LTR-pinned.
- Widgets read `ScripeTokens`/theme only — no raw `Color(0x...)` outside `core/theme`. Every screen/widget file carries `// REDESIGN-PENDING` header comment.
- Timeouts: connect 10s / receive 30s / send 60s. Retry: idempotent methods only.
- Android `allowBackup=false`, cleartext off. iOS Keychain accessibility `first_unlock_this_device` (never change post-ship).
- Commit after every green task. Conventional commits (`feat:`, `test:`, `chore:`, `docs:`).
- All tests must pass before commit; `flutter analyze` clean before every commit.

---

## Phase 0 — Project bootstrap

### Task 1: Flutter project + flavors + env

**Files:**
- Create: entire Flutter project at repo root (`flutter create`), `env/example.json`, `.gitignore` additions
- Modify: `android/app/build.gradle.kts` (flavors), `android/app/src/main/AndroidManifest.xml`, `ios/Runner/Info.plist`
- Create: `lib/core/config/app_config.dart`, `test/core/config/app_config_test.dart`

**Interfaces:**
- Produces: `AppConfig` — `AppConfig.fromEnvironment()` with `String apiBaseUrl`, `String flavor` (`dev|stg|prod`), `bool isProd`.

- [ ] **Step 1: Create project**

```bash
flutter create --org com.scripe --project-name scripe_coach --platforms android,ios .
```

- [ ] **Step 2: Env plumbing.** `env/example.json`:

```json
{ "API_BASE_URL": "https://api.dev.scripe.example/api/v1", "FLAVOR": "dev" }
```

`.gitignore` add: `env/*.json`, `!env/example.json`. Copy example → `env/dev.json`.

- [ ] **Step 3: Failing test** (`test/core/config/app_config_test.dart`):

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/config/app_config.dart';

void main() {
  test('AppConfig reads flavor and base url', () {
    const config = AppConfig(apiBaseUrl: 'https://x/api/v1', flavor: 'dev');
    expect(config.isProd, isFalse);
    expect(config.apiBaseUrl, endsWith('/api/v1'));
  });
}
```

- [ ] **Step 4: Implement** `lib/core/config/app_config.dart`:

```dart
class AppConfig {
  const AppConfig({required this.apiBaseUrl, required this.flavor});

  factory AppConfig.fromEnvironment() => const AppConfig(
        apiBaseUrl: String.fromEnvironment('API_BASE_URL'),
        flavor: String.fromEnvironment('FLAVOR', defaultValue: 'dev'),
      );

  final String apiBaseUrl;
  final String flavor;
  bool get isProd => flavor == 'prod';
}
```

- [ ] **Step 5: Android flavors** in `android/app/build.gradle.kts`: `flavorDimensions += "env"`; `productFlavors { create("dev") { applicationIdSuffix = ".dev" }; create("stg") { applicationIdSuffix = ".stg" }; create("prod") {} }`. Manifest: `android:allowBackup="false"`, `android:usesCleartextTraffic="false"`.

- [ ] **Step 6: Verify** `flutter test` + `flutter build apk --debug --flavor dev --dart-define-from-file=env/dev.json` both green. Commit `chore: bootstrap flutter project with flavors and env config`.

### Task 2: Dependencies, lints, CI

**Files:**
- Modify: `pubspec.yaml`, `analysis_options.yaml`
- Create: `.github/workflows/ci.yml`

- [ ] **Step 1: pubspec dependencies** (versions = latest compatible at execution time; floors here):

```yaml
dependencies:
  flutter: { sdk: flutter }
  flutter_localizations: { sdk: flutter }
  flutter_bloc: ^9.1.1
  bloc_concurrency: ^0.3.0
  equatable: ^2.0.7
  get_it: ^9.0.0
  go_router: ^17.5.0
  dio: ^5.11.0
  drift: ^2.34.0
  sqlite3: ^2.9.0
  sqlite3_flutter_libs_stub_note: # see Task 8 — cipher build hooks, no EOL packages
  path_provider: ^2.1.5
  path: ^1.9.0
  flutter_secure_storage: ^11.0.0
  connectivity_plus: ^7.0.0
  device_info_plus: ^12.0.0
  package_info_plus: ^9.0.0
  uuid: ^4.5.0
  json_annotation: ^4.9.0
  intl: any
dev_dependencies:
  flutter_test: { sdk: flutter }
  bloc_test: ^10.0.0
  mocktail: ^1.0.4
  build_runner: ^2.4.13
  json_serializable: ^6.9.0
  drift_dev: ^2.34.0
  flutter_lints: ^6.0.0
```

(Remove the stub-note line — it is a marker for the executor: **do not** add `sqlcipher_flutter_libs` or `sqlite3_flutter_libs`; encryption comes via build hooks in Task 10.)

- [ ] **Step 2: analysis_options** — `flutter_lints` + `prefer_final_locals: true`, `always_use_package_imports: true`, exclude `**/*.g.dart`.

- [ ] **Step 3: CI** `.github/workflows/ci.yml`:

```yaml
name: ci
on: [push, pull_request]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: subosito/flutter-action@v2
        with: { channel: stable }
      - run: flutter pub get
      - run: flutter analyze --fatal-infos
      - run: flutter test
      - run: cp env/example.json env/dev.json && flutter build apk --debug --flavor dev --dart-define-from-file=env/dev.json
```

- [ ] **Step 4:** `flutter pub get`, `flutter analyze` clean, commit `chore: dependencies, lints, ci pipeline`.

---

## Phase 1 — Core primitives

### Task 3: AppException + Result

**Files:**
- Create: `lib/core/errors/app_exception.dart`, `lib/core/errors/result.dart`
- Test: `test/core/errors/result_test.dart`

**Interfaces:**
- Produces: sealed `AppException` (subtypes: `NetworkException, TimeoutException, UnauthorizedException, ForbiddenException, ValidationException(Map<String, List<String>> fieldErrors), ConflictException, ServerException, StorageException, UnknownException` — each with `String? code`, `String? debugMessage`); sealed `Result<T>` with `Success<T>(T value)`, `Failure<T>(AppException error)`, and `R fold<R>({required R Function(T) onSuccess, required R Function(AppException) onFailure})`.

- [ ] **Step 1: Failing test:**

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/errors/app_exception.dart';
import 'package:scripe_coach/core/errors/result.dart';

void main() {
  test('fold routes success and failure', () {
    const Result<int> ok = Success(2);
    const Result<int> bad = Failure(NetworkException());
    expect(ok.fold(onSuccess: (v) => v * 2, onFailure: (_) => -1), 4);
    expect(bad.fold(onSuccess: (v) => v, onFailure: (e) => -1), -1);
  });
  test('validation exception carries field errors', () {
    const e = ValidationException(fieldErrors: {'email': ['invalid']});
    expect(e.fieldErrors['email'], ['invalid']);
  });
}
```

- [ ] **Step 2: Implement:**

```dart
// app_exception.dart
sealed class AppException implements Exception {
  const AppException({this.code, this.debugMessage});
  final String? code;
  final String? debugMessage;
}

class NetworkException extends AppException { const NetworkException({super.code, super.debugMessage}); }
class TimeoutException extends AppException { const TimeoutException({super.code, super.debugMessage}); }
class UnauthorizedException extends AppException { const UnauthorizedException({super.code, super.debugMessage}); }
class ForbiddenException extends AppException { const ForbiddenException({super.code, super.debugMessage}); }
class ValidationException extends AppException {
  const ValidationException({required this.fieldErrors, super.code, super.debugMessage});
  final Map<String, List<String>> fieldErrors;
}
class ConflictException extends AppException { const ConflictException({super.code, super.debugMessage}); }
class ServerException extends AppException { const ServerException({super.code, super.debugMessage}); }
class StorageException extends AppException { const StorageException({super.code, super.debugMessage}); }
class UnknownException extends AppException { const UnknownException({super.code, super.debugMessage}); }
```

```dart
// result.dart
import 'package:scripe_coach/core/errors/app_exception.dart';

sealed class Result<T> {
  const Result();
  R fold<R>({required R Function(T value) onSuccess, required R Function(AppException error) onFailure}) =>
      switch (this) {
        Success<T>(:final value) => onSuccess(value),
        Failure<T>(:final error) => onFailure(error),
      };
}

class Success<T> extends Result<T> { const Success(this.value); final T value; }
class Failure<T> extends Result<T> { const Failure(this.error); final AppException error; }
```

- [ ] **Step 3:** Test green → commit `feat: sealed error taxonomy and Result type`.

### Task 4: Redacting logger + observability slot

**Files:**
- Create: `lib/core/observability/app_logger.dart`, `lib/core/observability/crash_reporter.dart`
- Test: `test/core/observability/app_logger_test.dart`

**Interfaces:**
- Produces: `AppLogger` with `void log(String message)`, `void error(Object error, StackTrace? stack)`, static `String redact(String input)`; abstract `CrashReporter { Future<void> report(Object error, StackTrace? stack); }` + `NoopCrashReporter` (Sentry slot for later — org decision pending).

- [ ] **Step 1: Failing test:**

```dart
test('redacts bearer tokens and passwords', () {
  const line = 'Authorization: Bearer abc.def.ghi password":"hunter2"';
  final out = AppLogger.redact(line);
  expect(out.contains('abc.def.ghi'), isFalse);
  expect(out.contains('hunter2'), isFalse);
  expect(out, contains('[REDACTED]'));
});
```

- [ ] **Step 2: Implement** — regexes for `Bearer\s+[\w\-\.]+`, `"password"\s*:\s*"[^"]*"`, `"refreshToken"\s*:\s*"[^"]*"`, `"accessToken"\s*:\s*"[^"]*"` → `[REDACTED]`; `log` no-ops in release (`kReleaseMode`). Test green → commit `feat: redacting logger and crash reporter slot`.

### Task 5: l10n foundation (gen-l10n, ar+en)

**Files:**
- Create: `l10n.yaml`, `lib/core/l10n/arb/app_en.arb`, `lib/core/l10n/arb/app_ar.arb`
- Test: `test/core/l10n/l10n_test.dart`

- [ ] **Step 1:** `l10n.yaml`: `arb-dir: lib/core/l10n/arb`, `template-arb-file: app_en.arb`, `output-localization-file: app_localizations.dart`. Seed ARBs with: `appTitle`, `loginTitle`, `loginEmailLabel`, `loginPasswordLabel`, `loginSubmit`, `errorNetwork`, `errorTimeout`, `errorServer`, `errorValidation`, `offlineBanner`, `settingsTitle`, `settingsLanguage`, `settingsTheme`, `logout`, plus one six-category plural to lock the pattern:

```json
"playersCount": "{count, plural, zero{no players} one{{count} player} two{{count} players} few{{count} players} many{{count} players} other{{count} players}}",
"@playersCount": { "placeholders": { "count": { "type": "num" } } }
```

Arabic ARB fills real forms for all six categories (translator-quality Arabic; executor uses proper forms: `zero{لا لاعبين} one{لاعب واحد} two{لاعبان} few{{count} لاعبين} many{{count} لاعبًا} other{{count} لاعب}`).

- [ ] **Step 2: Test** — pump `MaterialApp(locale: Locale('ar'), ...)` and assert `AppLocalizations.of(ctx).playersCount(2)` returns the dual form. Run `flutter gen-l10n`, test green → commit `feat: gen-l10n foundation with arabic six-category plurals`.

### Task 6: ScripeTokens ThemeExtension + AppTheme

**Files:**
- Create: `lib/core/theme/scripe_tokens.dart`, `lib/core/theme/app_theme.dart`
- Test: `test/core/theme/app_theme_test.dart`

**Interfaces:**
- Produces: `ScripeTokens extends ThemeExtension<ScripeTokens>` — fields `Color signal, ink, canvas, surfaceRaised, structural, neutral, accentTextOnLight, danger; double radiusS, radiusM, radiusL; EdgeInsets padS, padM, padL`; `AppTheme.light()`/`AppTheme.dark()` returning `ThemeData` with the extension attached. **This file pair is the design-import swap point (spec D7).**

- [ ] **Step 1: Failing test:**

```dart
test('both themes expose ScripeTokens and honor the Lime rule', () {
  final dark = AppTheme.dark();
  final tokens = dark.extension<ScripeTokens>()!;
  expect(tokens.signal, const Color(0xFFC6FF00));
  // On a Lime fill the foreground is Ink, never white:
  expect(dark.colorScheme.onPrimary, const Color(0xFF0D0D0E));
  expect(AppTheme.light().extension<ScripeTokens>(), isNotNull);
});
```

- [ ] **Step 2: Implement** with Relay vNext provisional values (dark canvas `0xFF050506`, raised `0xFF151719`, structural `0xFF3F4347`, neutral `0xFFD7D8D6`, light canvas `0xFFF7F8F5`, light subtle `0xFFEEF0EB`, accent-on-light `0xFF4C6200`; `ColorScheme.fromSeed(seedColor: signal, brightness: ...)` then override `primary: signal`, `onPrimary: ink`, `surface: canvas`). `copyWith`/`lerp` implemented. Test green → commit `feat: provisional relay tokens and material 3 themes`.

---

## Phase 2 — Storage & data protection

### Task 7: TokenVault

**Files:**
- Create: `lib/core/auth/token_vault.dart`
- Test: `test/core/auth/token_vault_test.dart`

**Interfaces:**
- Consumes: `flutter_secure_storage` (constructor-injected `FlutterSecureStorage`), `StorageException`.
- Produces: `TokenVault` — `Future<void> saveSession({required String accessToken, required String refreshToken, required DateTime accessExpiresAt})`, `Future<SessionTokens?> readSession()` (`SessionTokens(accessToken, refreshToken, accessExpiresAt)`), `Future<void> clearSession()`, `Future<String> obtainDbKey()` (creates 256-bit random hex on first call), `Future<String> obtainDeviceId()` (uuid v4 once), `Future<void> purgeAll()`. **Doctrine: any `PlatformException` on read → clear + return null (logged-out), never crash.**

- [ ] **Step 1: Failing tests** (mocktail-mocked `FlutterSecureStorage`):

```dart
test('readSession returns null and clears when storage decrypt fails', () async {
  when(() => storage.read(key: any(named: 'key'))).thenThrow(PlatformException(code: 'x'));
  when(() => storage.delete(key: any(named: 'key'))).thenAnswer((_) async {});
  expect(await vault.readSession(), isNull);
  verify(() => storage.delete(key: 'access_token')).called(1);
});
test('obtainDbKey is stable across calls', () async { /* first call writes, second returns same */ });
test('purgeAll deletes every scoped key including db_key', () async { /* verifies delete for all 5 keys */ });
```

- [ ] **Step 2: Implement** with `AndroidOptions(encryptedSharedPreferences per package v11 defaults)`, `IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device)`. Keys: `access_token, refresh_token, access_expires_at, db_key, device_id`. Tests green → commit `feat: token vault with failure doctrine and scoped keys`.

### Task 8: Encrypted drift database + cipher check

**Files:**
- Create: `lib/core/db/app_database.dart` (drift tables: `OutboxEntries`, `SyncStates`), `lib/core/db/database_opener.dart`
- Modify: `pubspec.yaml` (hooks: `user_defines: sqlite3: source: sqlite3mc` per drift docs current path)
- Test: `test/core/db/app_database_test.dart`

**Interfaces:**
- Produces: `AppDatabase(QueryExecutor e)`; table `OutboxEntries` (`id` text PK = operationId UUID, `entity` text, `payload` text JSON, `clientSequence` int autoinc-unique, `createdAt` dateTime, `attemptCount` int default 0, `status` text default `'pending'`); table `SyncStates` (`entity` text PK, `cursor` text nullable, `updatedAt` dateTime). `DatabaseOpener.open({required String dbKey, required CipherProbe probe})` — applies `PRAGMA key`, then `probe.assertCipherActive(db)` (`PRAGMA cipher_salt` non-empty — **corrected 2026-08-17**: `PRAGMA cipher_version` does not exist in SQLite3MultipleCiphers; `cipher_salt` is the vendor-documented pragma that is empty until `PRAGMA key` succeeds, verified against SQLite3MultipleCiphers' own docs during Task 8) else throw `StorageException(code: 'CIPHER_MISSING')`. `abstract class CipherProbe` with real + fake impls (unit tests use in-memory NativeDatabase + `FakeCipherProbe`; real cipher verified on-device — recorded limitation).

- [ ] **Step 1: Failing tests:** outbox insert/readback ordered by `clientSequence`; `DatabaseOpener` throws `StorageException` when probe reports no cipher.
- [ ] **Step 2: Implement**, run `dart run build_runner build`. Tests green → commit `feat: encrypted drift database with outbox and cipher probe`.

### Task 9: PurgeService (crypto-shred)

**Files:**
- Create: `lib/core/db/purge_service.dart`
- Test: `test/core/db/purge_service_test.dart`

**Interfaces:**
- Consumes: `TokenVault.purgeAll()`, DB file path provider (injected `Future<Directory> Function()`), open-database handle closer.
- Produces: `PurgeService.purge()` — order: vault purge (kills db_key) → close DB → delete `coach.db`, `coach.db-wal`, `coach.db-shm` → delete attachment cache dir → `verifyShredded()` returns true only if DB files gone AND vault empty.

- [ ] **Step 1: Failing test** with temp dir + fake vault: create dummy `coach.db`/`-wal`/`-shm` files, run `purge()`, assert all three gone, vault purged, `verifyShredded()` true.
- [ ] **Step 2: Implement.** Tests green → commit `feat: crypto-shred purge service`.

---

## Phase 3 — Network

### Task 10: ApiClient + AuthInterceptor + backend error mapping

**Files:**
- Create: `lib/core/network/api_client.dart`, `lib/core/network/auth_interceptor.dart`, `lib/core/network/error_mapper.dart`
- Test: `test/core/network/error_mapper_test.dart`, `test/core/network/auth_interceptor_test.dart`

**Interfaces:**
- Produces: `ApiClient` (wraps configured `Dio`; `BaseOptions(baseUrl, connectTimeout: 10s, receiveTimeout: 30s, sendTimeout: 60s)`; exposes `Dio get dio`); `AuthInterceptor(TokenVault)` — injects `Authorization: Bearer <access>` and stamps `options.extra['auth_access_token'] = access`; `ErrorMapper.map(DioException|Response) → AppException` with rules: connectionError/socket → `NetworkException`; timeouts → `TimeoutException`; 401 → `UnauthorizedException(code: body.code)`; 403 → `ForbiddenException`; **422 → `ValidationException(fieldErrors from body.errors)`**; 409 → `ConflictException`; 5xx → `ServerException`; else `UnknownException`. `Accept-Language` header set from current locale provider (injected `String Function() localeTag`).

- [ ] **Step 1: Failing tests:** mapper table-driven over the status list above (422 body `{"errors": {"email": ["required"]}}` → fieldErrors); interceptor test with dio `RequestOptions` asserts header + extra stamp when vault has session, and no header when vault empty.
- [ ] **Step 2: Implement.** Tests green → commit `feat: api client, auth interceptor, backend error mapping`.

### Task 11: RefreshInterceptor (two guards) — the critical task

**Files:**
- Create: `lib/core/network/refresh_interceptor.dart`, `lib/core/auth/auth_token_refresher.dart`
- Test: `test/core/network/refresh_interceptor_test.dart`

**Interfaces:**
- Consumes: `TokenVault`, `AuthTokenRefresher` (`Future<SessionTokens> refresh()` — bare separate Dio; throws `UnauthorizedException` with backend code on failure), `void Function() onSessionExpired` callback (wired to AuthBloc in Task 20).
- Produces: `RefreshInterceptor extends QueuedInterceptor` implementing, on `onError` 401 from non-refresh endpoints:
  1. **Staleness guard:** if `err.requestOptions.extra['auth_access_token'] != (await vault.readSession())?.accessToken` → token already rotated → replay request with current token, resolve.
  2. **Single-flight:** `Future<SessionTokens>? _inFlight;` — set `_inFlight = _refresher.refresh()` **before any await**; all concurrent 401s await the same future; clear in `whenComplete`.
  3. Refresh success → save session, replay original request, resolve. Refresh failure with `SESSION_INVALID_TOKEN|SESSION_REVOKED|SESSION_EXPIRED` (or any error) → `vault.clearSession()`, call `onSessionExpired()`, reject with `UnauthorizedException`.
  4. Response carrying code `AUTH_ACCOUNT_DEACTIVATED` → reject with `UnauthorizedException(code: 'AUTH_ACCOUNT_DEACTIVATED')` (purge handled by AuthBloc).

- [ ] **Step 1: Failing tests** (fake refresher counting calls, fake adapter returning 401 then 200):

```dart
test('N parallel 401s trigger exactly one refresh', () async {
  // fire 5 concurrent requests that all 401 with the same stale token
  // assert refresher.callCount == 1 and all 5 complete with 200 replays
});
test('stale-token 401 replays without refreshing', () async {
  // vault token != stamped token -> replay, refresher.callCount == 0
});
test('refresh failure clears session and signals expiry once', () async {
  // refresher throws SESSION_REVOKED -> vault cleared, onSessionExpired called once, error is UnauthorizedException
});
```

- [ ] **Step 2: Implement exactly per interface.** Tests green → commit `feat: two-guard queued refresh interceptor`.

### Task 12: RetryInterceptor (idempotent-only)

**Files:**
- Create: `lib/core/network/retry_interceptor.dart`
- Test: `test/core/network/retry_interceptor_test.dart`

**Interfaces:**
- Produces: `RetryInterceptor({required Dio dio, int maxRetries = 3, Duration baseDelay = const Duration(milliseconds: 400)})` — retries **only** `GET`/`HEAD` on connection errors/timeouts/5xx; delay = `baseDelay * 2^attempt` + jitter (injected `Random`); never multipart; attempt count in `options.extra['retry_attempt']`.

- [ ] **Step 1: Failing tests:** GET with two 503s then 200 → succeeds with 3 adapter calls; POST with 503 → no retry (1 call); GET 404 → no retry.
- [ ] **Step 2: Implement.** Tests green → commit `feat: idempotent-only retry interceptor with jittered backoff`.

---

## Phase 4 — Auth feature

### Task 13: Auth DTOs + AuthApi

**Files:**
- Create: `lib/features/auth/data/models/login_request.dart`, `login_response.dart` (json_serializable), `lib/features/auth/data/auth_api.dart`
- Test: `test/features/auth/data/login_response_test.dart`

**Interfaces:**
- Produces: `LoginRequest(email, password, deviceId, deviceName)`; `LoginResponse` union-shaped DTO: `accessToken?, refreshToken?, accessExpiresAt?, requires2fa: bool, requiresWorkspaceSelection: bool, availableWorkspaces: List<WorkspaceSummary>, mustChangePassword: bool, subscriptionGrace: bool, isLocked: bool` (`WorkspaceSummary(id, name, isLocked, isDisabled)`); `AuthApi(ApiClient)` — `login(LoginRequest)`, `submit2fa(code)`, `selectWorkspace(id)`, `changePassword(old, new)`, `logout(refreshToken)`. **Exact endpoint paths/DTO fields verified against `CustomerAccountAuthController` + Identity contracts as the FIRST step of executing this task — adjust field names to backend truth, never invent.** `AuthTokenRefresher` implemented here on a bare `Dio`.

- [ ] **Step 1:** Read `SCRIPE-Backend/src/Host/API/Controllers/Auth/CustomerAccountAuthController.cs` + its request/response DTOs; record exact routes in a comment block; write serialization round-trip test from a captured-shape JSON fixture.
- [ ] **Step 2: Implement + build_runner.** Tests green → commit `feat: auth api and dtos matching identity contract`.

### Task 14: AuthBloc (5-state, backend-verified)

**Corrected 2026-08-17** — see design spec §7.2 and plan Deviations. The original "6-branch" premise (2FA, workspace selection, must-change-password, subscription grace, locked, authenticated) was based on the Identity module's operational user flow. Task 13 traced the real coach contract and confirmed: `mustChangePassword`/`subscriptionStatus`/`requiresWorkspaceSelection` are operational-user-only (zero coach-side assignment sites anywhere in the backend); `isLocked`/`isDisabled` don't exist as response fields. A coach login/2FA failure arrives as a 401/422 with an `errorCode`, not as a distinct response shape — it's an error on `Unauthenticated`/`Requires2FA`, not a separate state.

**Files:**
- Create: `lib/core/auth/auth_bloc.dart`, `auth_event.dart`, `auth_state.dart`, `lib/core/auth/safe_bloc.dart`
- Test: `test/core/auth/auth_bloc_test.dart`

**Interfaces:**
- Consumes: `AuthApi` (Task 13 — `login(LoginRequest)`, `submit2fa(...)`, `logout(refreshToken)`; note the login field is `username`, not `email` — it accepts a username OR an email value server-side, but the DTO field name is `username`), `TokenVault`, `PurgeService`.
- Produces: `SafeBloc<E, S> extends Bloc<E, S>` (guards emit-after-close). Events: `AppStarted, LoginSubmitted(username, password), TwoFactorSubmitted(code), SessionExpired, SessionRevoked, LogoutRequested, AccountDeactivated`. States (sealed): `AuthUnknown, Unauthenticated({AppException? error}), Authenticating, Requires2FA, Authenticated`. Transformers: `droppable()` on `LoginSubmitted`. `AccountDeactivated` → `PurgeService.purge()` → `Unauthenticated`. `SessionExpired`/`SessionRevoked` → clear session (already done by `RefreshInterceptor`, this event is the UI-side reaction) → `Unauthenticated`. `AppStarted`: vault session present → `Authenticated`, else `Unauthenticated`. A login/2FA call that throws any `AppException` (401 `AUTH_INVALID_CREDENTIALS`/`AUTH_ACCOUNT_LOCKED`/`AUTH_ACCOUNT_DEACTIVATED`, or 422 `2FA_INVALID_CODE`/`2FA_CODE_ALREADY_USED`/`2FA_NOT_ENABLED`) lands back on `Unauthenticated(error: ...)` (from the login form) or re-emits `Requires2FA` with the error surfaced for inline display (your call which — a failed 2FA attempt should let the user retry the code without re-entering username/password, so prefer keeping them on the 2FA state with the error attached rather than bouncing to `Unauthenticated`; if `Requires2FA` needs an `error` field to carry this, add it).

- [ ] **Step 1: bloc_test failing suite** — one test per real branch: login→tokens→`Authenticated`; login→`Requires2FA: true`→`Requires2FA`; login failure (401, `AUTH_INVALID_CREDENTIALS`)→`Unauthenticated(error: UnauthorizedException)`; login failure (401, `AUTH_ACCOUNT_LOCKED`)→`Unauthenticated(error: ...)` with that code preserved; 2FA failure (422, `2FA_INVALID_CODE`)→stays on `Requires2FA` (or equivalent) with error, not bounced to `Unauthenticated`; `SessionExpired`→`Unauthenticated`; `AccountDeactivated`→ purge called + `Unauthenticated`; double `LoginSubmitted` while authenticating → single api call (droppable).
- [ ] **Step 2: Implement.** Tests green → commit `feat: auth bloc five-state backend-verified machine`.

---

## Phase 5 — Sync core, device, connectivity

### Task 15: MutationCommand + atomic outbox append

**Files:**
- Create: `lib/core/sync/mutation_command.dart`, `lib/core/sync/outbox_repository.dart`
- Test: `test/core/sync/mutation_command_test.dart`

**Interfaces:**
- Consumes: `AppDatabase`.
- Produces: `OutboxRepository(AppDatabase)` — `Future<void> enqueueInTransaction(dynamic txn, OutboxOp op)`, `Stream<List<OutboxEntry>> pending()`, `Future<void> markDone(String operationId)`, `Future<void> bumpAttempt(String operationId)`; `OutboxOp({required String operationId, required String entity, required Map<String, dynamic> payload})`; `abstract class MutationCommand<TIn, TOut>` with `Future<Result<TOut>> execute(TIn input)` template calling `db.transaction(() async { final out = await performDomainWrite(txn, input); await outbox.enqueueInTransaction(txn, buildOp(input)); return out; })` — **domain write + outbox append in ONE transaction (spec §8)**.

- [ ] **Step 1: Failing tests:** command whose `performDomainWrite` throws → outbox stays empty (atomicity); successful command → domain row AND outbox row exist, `clientSequence` monotonic.
- [ ] **Step 2: Implement.** Tests green → commit `feat: mutation command with atomic outbox append`.

### Task 16: ConnectivityBloc + SyncService skeleton + OutboxWorker

**Files:**
- Create: `lib/core/sync/connectivity_bloc.dart`, `lib/core/sync/sync_service.dart`, `lib/core/sync/outbox_worker.dart`
- Test: `test/core/sync/outbox_worker_test.dart`

**Interfaces:**
- Produces: `ConnectivityBloc` (events `ConnectivityChanged(bool)`; states `Online/Offline`; constructor takes `Stream<bool>` — adapter from connectivity_plus lives in DI); `abstract class SyncService { Future<Result<void>> pushBatch(List<OutboxEntry> ops); Future<bool> isSessionValid(); }` (HTTP impl deferred to 2D; `NoopSyncService` now); `OutboxWorker(OutboxRepository, SyncService, ConnectivityBloc)` — FIFO by `clientSequence`, **calls `isSessionValid()` before every batch and hard-stops when false (revoked-device P0)**, backoff on failure via `bumpAttempt`.

- [ ] **Step 1: Failing tests:** worker pushes pending ops in sequence order when online; does nothing offline; `isSessionValid() == false` → zero `pushBatch` calls.
- [ ] **Step 2: Implement.** Tests green → commit `feat: connectivity bloc, sync service seam, outbox worker`.

### Task 17: OfflineLease + InactivityService + screenshot policy

**Files:**
- Create: `lib/core/sync/offline_lease.dart`, `lib/core/device/inactivity_service.dart`, `lib/core/device/screen_privacy.dart`
- Test: `test/core/sync/offline_lease_test.dart`, `test/core/device/inactivity_service_test.dart`

**Interfaces:**
- Produces: `OfflineLease(TokenVault-adjacent store)` — `Future<void> renew(DateTime maxOfflineUntil)`, `Future<LeaseStatus> check(DateTime now)` → `active | expired`; expired is consumed by bootstrap → purge + re-bootstrap (wired Task 21). Default horizon 7 days (constructor param). `InactivityService({required Duration lockAfter (5 min), required Duration reauthAfter (15 min), required void Function() onLock, required void Function() onReauthRequired})` with `void touch()` — pure timer logic, fully unit-testable via injected clock (`DateTime Function() now`). `ScreenPrivacy` — platform-channel stub: Android `FLAG_SECURE` set once at startup; iOS overlay hooks on `didEnterBackground`/`willEnterForeground` (method-channel skeleton + native code ~30 lines each platform; own code, no third-party package until their native source is audited — spec §9.5).

- [ ] **Step 1: Failing tests:** lease `check` boundary (expired exactly at horizon); inactivity fires `onLock` at 5 min idle and not before, `touch()` resets.
- [ ] **Step 2: Implement (native FLAG_SECURE in MainActivity.kt `onCreate`; iOS AppDelegate overlay).** Tests green → commit `feat: offline lease, inactivity service, screen privacy`.

---

## Phase 6 — App assembly

### Task 18: General widget library

**Files:**
- Create in `lib/core/widgets/`: `app_scaffold.dart`, `app_button.dart`, `app_text_field.dart`, `app_switch.dart`, `app_card.dart`, `app_list_tile.dart`, `app_empty_state.dart`, `app_error_state.dart`, `app_loading.dart`, `app_banner.dart`, `app_dialog.dart`, `app_avatar.dart`
- Test: `test/core/widgets/app_button_test.dart`, `test/core/widgets/app_switch_test.dart`

**Interfaces:**
- Produces: all widgets token-driven (`Theme.of(context).extension<ScripeTokens>()!`), each file headed `// REDESIGN-PENDING`. `AppButton({required String label, required VoidCallback? onPressed, AppButtonVariant variant = .primary})` (primary = Lime fill + Ink foreground); `AppTextField({required String label, String? errorText, bool obscure = false, TextInputType? keyboardType, TextEditingController? controller})`; `AppSwitch({required bool value, required ValueChanged<bool> onChanged, required String label})` — **switch wrapped in `Directionality(textDirection: TextDirection.ltr)` around the Switch widget ONLY (never a layout wrapper div-style container), label stays in ambient direction — LTR-pinned rule**; `AppBanner.offline(context)` variant.

- [ ] **Step 1: Failing widget tests:** primary AppButton renders Ink-on-Lime (find text style/colors from tokens); AppSwitch inside `Directionality(rtl)` still lays the Switch LTR while the label is RTL.
- [ ] **Step 2: Implement all 12 files.** Tests green → commit `feat: token-driven general widget library`.

### Task 19: Router + redirect authority

**Files:**
- Create: `lib/core/router/app_router.dart`, `lib/core/router/auth_redirect.dart`
- Test: `test/core/router/auth_redirect_test.dart`

**Interfaces (corrected 2026-08-17 — 5 real states, no workspace/change-password routes; see Task 14):**
- Consumes: `AuthState` (Task 14).
- Produces: pure function `String? authRedirect({required AuthState state, required String location})` mapping: `AuthUnknown→/splash`, `Unauthenticated→/login`, `Requires2FA→/login/2fa`, `Authenticated` on any `/login*|/splash` → `/home`, else null. `appRouter(AuthBloc)` — GoRouter with `refreshListenable` bridging bloc stream, **single top-level `redirect` delegating to `authRedirect`, no per-route guards, no `onExit`** (flutter#189578). Routes: `/splash, /login, /login/2fa, /locked, /home (StatefulShellRoute: /home, /settings)`. (`/locked` is Task 17's local inactivity lock — a redirect driven by `InactivityService`, layered on top of an authenticated session, not part of `authRedirect`'s `AuthState` mapping; wire its own guard in Task 20's composition root or as a second, narrower redirect — your call, keep it separate from the `AuthState`-driven one above.)

- [ ] **Step 1: Failing tests:** table-driven over every state×location pair above (pure function — no widget pumping needed).
- [ ] **Step 2: Implement.** Tests green → commit `feat: single-authority auth redirect router`.

### Task 20: Composition root + bootstrap + app shell

**Corrected 2026-08-17 — two pre-flight fixes:**
1. **Ordering gap**: the original interface line said "locale from `LocaleBloc` (Task 22)" — but Task 22 (which builds `LocaleBloc`) comes AFTER this task in the sequence. `LocaleBloc` does not exist yet. Fixed below: `ScripeCoachApp` takes a `Locale` (or `ValueListenable<Locale>`) parameter with a fixed default (`Locale('en')`) for now, structured so Task 22 can pass `LocaleBloc`'s stream/value into that same parameter later without restructuring `ScripeCoachApp`. Task 22's own brief is amended to wire into this seam.
2. **Build gate**: this machine has a known, independently-diagnosed, machine-level JVM/Gradle AF_UNIX loopback-socket defect that blocks `flutter build apk` locally (unrelated to app code — see SDD ledger). The project's standing local-verification policy for the rest of this run is `flutter analyze` + `flutter test`; `flutter build apk` is deferred to CI. Step 2 below is amended accordingly.

**Files:**
- Create: `lib/core/di/injection.dart`, `lib/app/bootstrap.dart`, `lib/app/scripe_coach_app.dart`, `lib/app/app_bloc_observer.dart`, `lib/main.dart`
- Test: `test/app/app_bloc_observer_test.dart`

**Interfaces:**
- Produces: `configureDependencies(AppConfig)` — registers (lazy) config, logger, vault (via `TokenVault.createStorage()` — Task 7's forward note: this factory MUST be used, or iOS Keychain accessibility silently reverts to the package default `KeychainAccessibility.unlocked` instead of the required `first_unlock_this_device`), db opener, purge, **exactly one** `ApiClient` instance app-wide (Task 11's forward note: `RefreshInterceptor._inFlight` is per-instance state — a second `ApiClient`/`RefreshInterceptor` instance would reintroduce the concurrent-refresh race Task 11 built two guards to prevent) with interceptor chain **order: Auth → Refresh → Retry → debug logger**, AuthApi/refresher, AuthBloc, ConnectivityBloc, worker, lease, inactivity; `RefreshInterceptor.onSessionExpired` wired to `authBloc.add(SessionExpired())`. **Decide and document** (Task 12's forward note, left open there) whether `RetryInterceptor` also attaches to `RefreshInterceptor`'s bare replay/refresh Dio clients — nothing prevents it (only `RefreshInterceptor` itself is excluded from those clients, per Task 11's deadlock reasoning), but nothing requires it either; your call, just make it a decision, not a silent gap. **Wire `OfflineLease.renew()`/`renewWithDefaultHorizon()` synchronously as part of session establishment** (Task 17's forward note: `OfflineLease.check()` treats "never renewed" as `active` by design, specifically so a fresh login doesn't self-destruct before its first renew — that only holds if renew is actually called at login, not deferred to "next sync"). **Wire the `/locked` route to `InactivityService`** (Task 19's forward note: `InactivityService` is a plain callback service — `onLock`/`onReauthRequired` — with no `Stream`/`Listenable` of its own, deliberately left unwired from `authRedirect`; this task is where it gets connected, e.g. a second, narrower redirect/listener layered on top of the `AuthState`-driven one, your call on exact mechanism). `bootstrap()`: ensureInitialized → orientation portrait → `FlutterError.onError` + `PlatformDispatcher.onError` → crash reporter slot → DI → `runApp`. `AppBlocObserver extends BlocObserver` — `onEvent` logs redacted event runtimeType (the audit/intent hook), `onError` → crash reporter. `ScripeCoachApp`: `MaterialApp.router` with themes (Task 6), l10n delegates, **`locale` parameter defaulting to `Locale('en')` for now (see ordering-gap fix above — Task 22 wires in `LocaleBloc` later)**, router (Task 19).

- [ ] **Step 1: Failing test:** observer forwards `onError` to injected `CrashReporter` fake; logs event type without payload (redaction — assert payload text absent).
- [ ] **Step 2: Implement. Verify with `flutter analyze` + `flutter test` (this machine's standing local gate — see build-gate fix above; do not spend time on `flutter build apk` here).** Commit `feat: composition root, bootstrap, app shell with audit observer`.

### Task 21: Screens — splash, login flow, locked

**Corrected 2026-08-17** — dropped `workspace_selection_view.dart`/`change_password_view.dart` (no backend support for coaches, see Task 14/design spec §7.2). Four screens, not six.

**Files:**
- Create: `lib/features/auth/presentation/views/splash_view.dart`, `login_view.dart`, `two_factor_view.dart`, `locked_view.dart` (+ each with `widgets/<name>_body.dart` per house convention)
- Test: `test/features/auth/presentation/login_view_test.dart`

**Interfaces:**
- Consumes: `AuthBloc`, widget library, l10n. All visuals = plain `AppScaffold` + library widgets, `// REDESIGN-PENDING`.
- Produces: Splash dispatches `AppStarted` (+ lease check → purge path when expired); Login form (**`username`+password, not `email`+password** — the backend field is `username` and accepts a username or email value; `AppButton` submit → `LoginSubmitted`, error from `Unauthenticated(error: AppException)` rendered inline via a code→localized-message lookup — real login failures are 401 with an `errorCode` (`AUTH_INVALID_CREDENTIALS`/`AUTH_ACCOUNT_LOCKED`/`AUTH_ACCOUNT_DEACTIVATED`), not a 422 `ValidationException` with per-field errors, so don't build field-level error rendering for the login form specifically); 2FA code form (error from whatever state Task 14 lands on after a failed attempt — `2FA_INVALID_CODE`/`2FA_CODE_ALREADY_USED`/`2FA_NOT_ENABLED`, rendered the same way, user can retry the code without re-entering credentials); locked view with re-auth button (this is Task 17's local inactivity lock, not a backend-driven screen).

- [ ] **Step 1: Failing widget test:** pump LoginView with mocked AuthBloc; enter values, tap submit → verify `LoginSubmitted` added; seed state `Unauthenticated(error: UnauthorizedException(code: 'AUTH_INVALID_CREDENTIALS'))` → inline error text visible (localized from the code, not a raw backend string).
- [ ] **Step 2: Implement all four views.** Tests green → commit `feat: auth flow placeholder screens`.

### Task 22: Home shell + settings + LocaleBloc/ThemeBloc

**Files:**
- Create: `lib/features/home/presentation/views/home_view.dart`, `lib/features/settings/presentation/views/settings_view.dart`, `lib/features/settings/presentation/blocs/locale_bloc.dart`, `theme_bloc.dart`
- Modify: `lib/app/scripe_coach_app.dart`, `lib/core/di/injection.dart` (Task 20 built these with a fixed `Locale('en')` default and static light/dark theme, exactly so this task could wire in the real blocs without restructuring — see Task 20's ordering-gap note)
- Test: `test/features/settings/locale_bloc_test.dart`

**Interfaces:**
- Produces: `LocaleBloc` (events `LocaleChanged(Locale)`; persisted via injected key-value store abstraction over shared prefs-free simple file or secure-storage-free plain prefs — use `SharedPreferencesAsync` wrapper `KeyValueStore` with in-memory fake for tests); `ThemeBloc` (`ThemeModeChanged`); Home = shell with bottom nav (Home/Settings), offline `AppBanner` driven by `ConnectivityBloc`, sync-status stub text; Settings = language switch (en/ar — full RTL relayout), theme selector, logout (`LogoutRequested` → revoke), about (package_info version). **Also wire `LocaleBloc`/`ThemeBloc` into `ScripeCoachApp`'s `locale`/`themeMode` in this task** — register both in `injection.dart`, replace `scripe_coach_app.dart`'s fixed `Locale('en')` default with the bloc-driven value (`BlocBuilder`/equivalent), same for theme mode. This closes the seam Task 20 deliberately left open.

- [ ] **Step 1: bloc_test:** LocaleBloc persists + emits; Arabic selection produces `Locale('ar')`.
- [ ] **Step 2: Implement, including the `ScripeCoachApp`/`injection.dart` wiring above.** Verify with `flutter analyze` + `flutter test` (this machine's standing local gate — `flutter build apk`/`flutter run` on a real device aren't available here; if you have a way to sanity-check RTL relayout via a widget test, do so, otherwise note it as manually-unverifiable-here). Tests green → commit `feat: home shell and settings with locale and theme blocs`.

### Task 23: Repo docs + final gates

**Files:**
- Modify: `README.md` (run/flavor/env instructions, architecture pointer, RTL review checklist)
- Create: `docs/architecture/edge-case-verification.md` (checklist copy of spec §20 with per-item test pointers)

- [ ] **Step 1:** README: setup (`cp env/example.json env/dev.json`), run commands per flavor, test command, l10n regen, build_runner, links to spec + plan. Edge-case doc maps each spec §20 item → test file or "manual/deferred (reason)". Note in the README's verification section that local `flutter build apk` is currently blocked on the dev machine used to build this skeleton by a diagnosed, machine-level JVM/Gradle defect unrelated to app code (see SDD ledger) — CI is the authoritative Android build gate until that's resolved.
- [ ] **Step 2: Full gate.** `flutter analyze --fatal-infos` + `flutter test` (this machine's standing local gate). Debug builds for both flavors (dev/stg) are CI's job (Task 2's workflow) — if you have working local `flutter build apk` (i.e. you're not hitting the diagnosed defect), run both flavors and report the result; if you hit the same defect, don't re-diagnose it, just note it and move on. All green (analyze+test, plus builds if available) → commit `docs: readme and edge-case verification map`.

---

## Phase 7 — Branding

### Task 24: App icon from the real SCRIPE brand mark

**Added 2026-08-17** (appended after Task 23 was already dispatched-adjacent; independent scope, no dependency on or from any other task — safe to run any time after Task 1 exists).

**Why:** the app must never ship with the default Flutter launcher icon. `SCRIPE-Frontend` (sibling repo, `D:\01_PROJECTS\SCRIPE\SCRIPE-Frontend`) already holds the canonical brand mark — the "Relay Grid" — as committed source-of-truth assets. `DESIGN.md` in that repo is explicit: **never redraw, reinterpret, auto-trace, or regenerate the Relay Grid geometry.** This task copies the existing canonical files byte-for-byte and wires them through standard icon tooling — it does not recreate the mark in any way.

**Files:**
- Create: `assets/branding/source/app_logo_1024.png` (byte-identical copy of `D:\01_PROJECTS\SCRIPE\SCRIPE-Frontend\public\brand\app-logo-1024.png` — 1024×1024 RGBA PNG, verified)
- Create: `assets/branding/source/app_logo.svg` (byte-identical copy of `D:\01_PROJECTS\SCRIPE\SCRIPE-Frontend\public\brand\app-logo.svg` — vector source, kept for future in-app use; not consumed by anything yet, so not declared in `pubspec.yaml` assets)
- Create: `docs/architecture/brand-asset-inventory.md` (documents what's available in `SCRIPE-Frontend/public/brand/` for later screen/splash work — see Step 3)
- Modify: `pubspec.yaml` (add `flutter_launcher_icons` dev dependency + config block)

- [ ] **Step 1: Copy the canonical assets unmodified.**

```bash
mkdir -p assets/branding/source
cp "/d/01_PROJECTS/SCRIPE/SCRIPE-Frontend/public/brand/app-logo-1024.png" assets/branding/source/app_logo_1024.png
cp "/d/01_PROJECTS/SCRIPE/SCRIPE-Frontend/public/brand/app-logo.svg" assets/branding/source/app_logo.svg
```

Verify the PNG is untouched (must still be exactly 1024×1024, RGBA):

```bash
file assets/branding/source/app_logo_1024.png
```

Expected: `PNG image data, 1024 x 1024, 8-bit/color RGBA, non-interlaced`. If this doesn't match, stop — do not proceed with a modified asset.

- [ ] **Step 2: Wire up flutter_launcher_icons.**

```bash
flutter pub add --dev flutter_launcher_icons
```

Add to `pubspec.yaml` (top level, alongside the existing `flutter:` block):

```yaml
flutter_launcher_icons:
  android: true
  ios: true
  image_path: "assets/branding/source/app_logo_1024.png"
  min_sdk_android: 21
  adaptive_icon_background: "#050506"
  adaptive_icon_foreground: "assets/branding/source/app_logo_1024.png"
  remove_alpha_ios: true
```

(`#050506` is the Void/darkest canvas token from `SCRIPE-Frontend/DESIGN.md` §2.1 — the mark reads correctly against it, matching the same background the web app uses behind the mark.)

Run generation:

```bash
dart run flutter_launcher_icons
```

- [ ] **Step 3: Document the available brand asset inventory** for whoever builds real screens later (this directly answers "what assets exist to use" — inventory only, nothing here is wired into any screen). Create `docs/architecture/brand-asset-inventory.md`:

```markdown
# Brand asset inventory (source: SCRIPE-Frontend/public/brand/)

Canonical source lives in the `SCRIPE-Frontend` sibling repo — this app does not vendor
copies except where explicitly wired (see Task 24). Do not redraw, re-trace, or
AI-regenerate any of these per `SCRIPE-Frontend/DESIGN.md`'s brand rule.

| Asset | Path (in SCRIPE-Frontend) | Used for |
|---|---|---|
| App icon source | `public/brand/app-logo-1024.png` | Launcher icon (wired, Task 24) |
| Mark, vector | `public/brand/app-logo.svg` | Copied to `assets/branding/source/`, unwired — available for splash/in-app mark when screens are redesigned |
| Favicon set | `public/brand/favicon.svg`, `favicon-16x16.png`, `favicon-32x32.png`, `favicon.ico` | Web only — not applicable to this app (Android+iOS only, spec D3) |
| Cinematic auth stage asset | `public/brand/auth/login-relay-grid-3d-EXACT-LOOK.svg`, `login-relay-grid-3d.png` | Reference for the eventual redesigned login screen's "canonical 3D mark" auth-stage treatment (`DESIGN.md` §1.1, approved use class 3) — not used by the current placeholder login screen (Task 21), which stays `// REDESIGN-PENDING` |

When the external design system import lands (spec §21 open items), re-check this table —
more assets may exist in `SCRIPE-Frontend` by then that aren't listed here yet.
```

- [ ] **Step 4: Verify icons generated and analyze is clean.**

```bash
flutter analyze --fatal-infos
```

`flutter build apk` is this machine's standing exception (diagnosed machine-level JVM/Gradle defect, see SDD ledger) — CI (Task 2's workflow) is the authoritative build gate; if local `flutter build apk` happens to work for you, run it and report the result, otherwise don't re-diagnose it.

Manually confirm (self-review, not automatable): open `android/app/src/main/res/mipmap-xxxhigh dpi/ic_launcher.png` (or equivalent generated mipmap) and visually check the mark isn't clipped by the adaptive-icon circular mask — if it looks cropped, report `DONE_WITH_CONCERNS` rather than trying to re-pad the source asset yourself (padding the canonical mark is a design decision, not an implementation one).

- [ ] **Step 5: Commit.**

```bash
git add assets/branding pubspec.yaml pubspec.lock android/app/src/main/res ios/Runner/Assets.xcassets docs/architecture/brand-asset-inventory.md
git commit -m "feat: use real SCRIPE brand mark for app icon"
```

---

## Self-review record

- **Spec coverage:** D1→Tasks 8,9,15,16,17; D2→14,18–22 (Bloc everywhere incl. Locale/Theme/Connectivity blocs); D3→6,18; D4→13,14; D5→15; D6→18,21,22 (placeholders only); D7→6; D8→8; D9→ manifest hardening (1), vault (7), cipher (8), purge (9), privacy (17), obfuscation flag documented in README build section (23); D10→5,22. Spec §20 edge cases: items 3,4 → Task 11 tests; 12 → Task 15; 6 → Task 16; 8 → Task 17+21; 9,10 → Task 7 doctrine + Task 14 purge; 11 → Task 8; 14 → Task 22; 17 → Task 14 droppable; 18 → Task 21; remainder mapped in Task 23 doc as manual/deferred with reasons.
- **Placeholder scan:** clean — every task carries concrete interfaces; Task 13 intentionally defers exact endpoint strings to a verified backend read (recorded as its Step 1, not a TBD).
- **Type consistency:** `Result`/`AppException` (T3) consumed by T10–T16; `SessionTokens` (T7) consumed by T11,T13; `AuthState` names (T14) match redirect map (T19); `OutboxEntry`/`clientSequence` (T8) match worker (T16).
- **Task 24 (added post-hoc):** independent of the dependency graph above — real app icon from the canonical brand mark, plus a documented asset inventory for future screen work. No placeholders; exact source paths and exact config given.
