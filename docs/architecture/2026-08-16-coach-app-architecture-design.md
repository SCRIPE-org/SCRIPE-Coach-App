# SCRIPE Coach App — Architecture Design Specification

**Date:** 2026-08-16
**Status:** DRAFT — awaiting review sign-off. No implementation until approved.
**Governing authority:** `SCRIPE-Vertical/football-academy-os/mvp/SCRIPE_Football_Intelligence_MVP_Execution_Blueprint.md` (§22 app layering, §23 sync protocol), SCRIPE master blueprint stack, `AGENTS.md`.
**Research basis:** `reports/research/2026-08-16-flutter-coach-app-architecture/` (154 source files, verbatim quotes, credibility scores) in the SCRIPE root repo.

---

## 1. Ratified decisions

| # | Decision | Choice | Notes |
|---|---|---|---|
| D1 | Offline foundations | **Offline-ready core from day 1** | Blueprint mandate: "Offline-first field operation is mandatory"; acceptance: usable through a full training day without connectivity |
| D2 | State management | **flutter_bloc, Bloc everywhere** | Events for every screen. Event stream doubles as audit/intent log (BlocObserver hook). Flip-rule: reassess if flutter_bloc passes ~24 months without a release |
| D3 | UI platform | **Single Material 3 + SCRIPE tokens** | No flutter_platform_widgets, no Cupertino dual-surface |
| D4 | Auth integration | **Native first-party login** against Identity (`UserAuthController`) | Access + rotating refresh tokens; OIDC/PKCE not used for first-party app |
| D5 | Application layer | **Use-case commands for mutations only** | Honors Blueprint §22 Application layer; mutations own the atomic domain-write + outbox transaction. Reads go Bloc → repository. Deliberate scoped interpretation — recorded here |
| D6 | UI scope now | **Minimal placeholder screens only** | Full design system will be imported later (external design delivery). No screen visual design now. No UI copied from Deals |
| D7 | Provisional theming | **Relay vNext tokens from `SCRIPE-Frontend/DESIGN.md`** | Single swap-point (`ScripeTokens` ThemeExtension) for the incoming design system |
| D8 | Persistence | **drift (SQLite), encrypted from v1** | Blueprint constrains store to SQLite. Hive/Isar out of contract (and unmaintained) |
| D9 | Security bar | **OWASP MAS-L2 test profile before pilot** | All MASVS-AUTH tests are L2; youth/safeguarding data. MAS-R items on release builds |
| D10 | Localization | **ar + en via gen-l10n**, RTL first-class | Western Arabic numerals (0–9) app-wide in both locales (coach data density; `intl` Arabic-Indic digit handling is permanently inconsistent — dart-lang/i18n#197). Changeable later by convention, not by scattered code |

**What is explicitly reused from Deals (patterns only, zero UI):** feature-first folder shape, `data/domain/presentation` split, view → consumer → body widget convention, Safe base classes concept, BlocObserver concept, retry-with-backoff concept, session-expiry single-authority concept.

**What is explicitly rejected from Deals:** 15-minute timeouts, no-refresh-flow logout-on-401, `.env` as bundled asset, non-idempotent POST retry, UI calls from the network layer, static service classes, whole-user-blob in secure storage, double JSON serialization, dartz, flutter_dotenv, flutter_platform_widgets, intl_utils generator, firebase_auth, all screens/designs/assets.

---

## 2. Scope

### In scope (skeleton slice)
- Full core foundation: network, auth/session, offline core, device security hooks, DI, routing, theming tokens, l10n, error handling, observability, general widget library.
- Functional-but-unstyled screens: Splash, Login (5-state auth flow, §7.2 — corrected 2026-08-17, no Workspace Selection or Must-Change-Password screens: no backend support for coaches), 2FA entry, Home shell (bottom-nav stub), Settings (locale/theme/logout/about). Every screen carries a `// REDESIGN-PENDING` marker and is built exclusively from the general widget library so the design import is a token/widget swap, not a rewrite.
- CI: analyze + test + debug builds.

### Out of scope (deferred, slots prepared)
- All 2D feature workflows (roster, pitch, evaluations, attendance, trials).
- Push notifications (FCM), media capture/upload (`attachmentRefs` — flagged least-researched area), biometrics UX flows beyond key-binding scaffolding, certificate pinning ON (needs cert-rotation runbook), melos monorepo, Sentry activation (needs SCRIPE org account decision — never a personal account).

---

## 3. Project shape

- App lives at the **root of the `SCRIPE-Coach-App` repo** (git submodule of SCRIPE root).
- `flutter create` targets: **Android + iOS only.**
- Org `com.scripe`, application id `com.scripe.coach` (+ `.dev` / `.stg` suffix per flavor), project name `scripe_coach`.
- **Flavors:** `dev` / `stg` / `prod` as native Android product flavors + iOS schemes, selected with `--flavor`, read in Dart via `appFlavor`. Per-flavor config via `--dart-define-from-file=env/<flavor>.json` (real files gitignored; `env/example.json` committed). `--dart-define` values are **not secret** — the app ships zero secrets by design (base URL + non-secret config only).
- Android: `allowBackup=false`, `usesCleartextTraffic=false`. Release builds: `--obfuscate --split-debug-info` (MAS-R), R8 default-on.

---

## 4. Layering (Blueprint §22 contract)

| Blueprint layer | In this app | Folder |
|---|---|---|
| Presentation | Screens, widgets, Blocs | `features/*/presentation`, `core/widgets` |
| Application | **Mutation use-case commands**, local validation, orchestration, conflict presentation | `features/*/application`, `core/sync` |
| Domain | Offline entities, operation commands, state rules, value objects | `features/*/domain`, `core/errors` |
| Data | drift store, API client, sync engine, mappers | `features/*/data`, `core/network`, `core/db` |
| Infrastructure | Device registration, connectivity, secure storage, telemetry, crash reporting | `core/auth`, `core/device`, `core/observability` |

Rules:
- Blocs never touch dio or drift directly.
- Every **mutation** goes through a use-case command; the command wraps domain write + outbox append in **one drift transaction**.
- Reads: Bloc → repository (no ceremony class for trivial queries). This scoping of §22 is decision D5.

---

## 5. Folder structure

```
lib/
├── app/                       # ScripeCoachApp, bootstrap sequence, AppBlocObserver
├── core/
│   ├── network/               # ApiClient, interceptors (auth, refresh, retry, logging)
│   ├── auth/                  # AuthBloc, TokenVault, session models, login state machine
│   ├── device/                # DeviceIdentity, inactivity lock, screenshot policy
│   ├── db/                    # drift database, outbox + sync_state tables, cipher check
│   ├── sync/                  # SyncService, outbox worker, ConnectivityBloc, offline lease
│   ├── di/                    # get_it composition root ONLY; constructor injection everywhere else
│   ├── router/                # go_router, single redirect authority, shell routes
│   ├── theme/                 # ScripeTokens ThemeExtension (design-import swap point)
│   ├── l10n/                  # arb files (ar, en), gen-l10n config
│   ├── errors/                # sealed AppException tree, Result<T>
│   ├── observability/         # redacting logger, crash-reporting slot, audit hook
│   └── widgets/               # general widget library (token-driven, swap-ready)
└── features/
    ├── auth/                  # data / domain / application / presentation
    ├── home/                  # shell stub
    └── settings/
```

---

## 6. Network stack

- **dio ~5.11**, interceptor order:
  1. `AuthInterceptor` — injects `Authorization` from TokenVault; stamps the token used onto `options.extra['auth_token']`.
  2. `RefreshInterceptor` (**`QueuedInterceptor`**) — see §7. `QueuedInterceptor` is *not* a mutex (request/response/error run as three parallel queues) — hence the two-guard design.
  3. `RetryInterceptor` — **idempotent methods only** (GET/HEAD), exponential backoff + jitter, max 3, never multipart.
  4. Debug-only pretty logger with mandatory `Authorization`/PII redaction.
- Timeouts: connect **10 s**, receive **30 s**, send **60 s** (media paths override later).
- Typed JSON end-to-end (json_serializable; freezed optional per-model, never mandated — Dart macros are cancelled, no bets on them).
- Repositories return `Result<T>` = sealed `Success<T> | Failure(AppException)`.
- Transport facts honored: validation errors arrive as **422**; culture rides **only** on `Accept-Language`; tenant rides in the JWT claim — **no tenant header** (X-Tenant-Context is system-admin drill-down only).

---

## 7. Auth & session

### 7.1 Token lifecycle (backend-verified constraints)
- Refresh tokens **rotate and revoke immediately with zero grace** (`RevokedReason = "Replaced by new token"`). Two concurrent refresh calls → the second gets `SESSION_REVOKED` → spurious logout. Therefore **two guards**:
  1. **Single-flight**: one shared refresh `Future`; concurrent 401s await the same completer. The Future is stored **before any `await`**.
  2. **Staleness check**: on 401, compare the token stamped on the failed request against the current vault token; if they differ, a refresh already happened — replay with the new token, do not refresh again.
- Refresh call runs on a **separate bare Dio instance** (no interceptors; avoids recursion).
- Backend `ClockSkew = TimeSpan.Zero` → tokens die exactly on time and handset drift is our problem. **Proactive refresh at `expiresAt − 90 s`**, deadline derived locally at token receipt (never trust device wall-clock alone against server `exp`).
- Error-code branching (from `Core.Application/Localization/ErrorCodes.cs`):
  - plain 401 on a normal endpoint → refresh once → replay;
  - `SESSION_INVALID_TOKEN` / `SESSION_REVOKED` / `SESSION_EXPIRED` from the refresh endpoint → hard logout;
  - `AUTH_ACCOUNT_DEACTIVATED` → hard logout **+ full local purge (§9.4)**.

### 7.2 Login state machine (corrected 2026-08-17 — see Task 13 finding below)

**Original premise was wrong for coach users.** The initial design assumed a 6-branch machine (2FA, workspace selection, must-change-password, subscription grace, locked, authenticated), mirroring the deep-research report's read of the Identity module's *admin* login flow. Task 13's implementation traced the real coach-facing contract (`UserAuthController` → `UserLoginCommandHandler`/`VerifyUser2FACommandHandler` → `TokenResponse`) and a second, independent review re-traced it from scratch. Both confirm: `mustChangePassword`, `subscriptionStatus`/`gracePhase`, and `requiresWorkspaceSelection` exist on the shared `TokenResponse` DTO but are set **only** by admin-side handlers — every assignment site in the backend is admin code, with zero coach-side equivalents. `isLocked`/`isDisabled` are not response fields at all. A coach gets exactly one tenant, always. There is no workspace-selection or change-password endpoint reachable by a coach (the admin flow doesn't even have a workspace-selection *endpoint* — it's "re-call login with the chosen tenantId"; change-password is `POST /admins/{id}/change-password`, admin-only).

**Real coach login surface (verified):**
- `POST /auth/user/login` → success (tokens) | `Requires2FA: true` (empty tokens) | 401 with `errorCode` ∈ `AUTH_INVALID_CREDENTIALS | AUTH_ACCOUNT_LOCKED | AUTH_ACCOUNT_DEACTIVATED`.
- `POST /auth/user/2fa/verify` → success (tokens) | 422 with `errorCode` ∈ `2FA_INVALID_CODE | 2FA_CODE_ALREADY_USED | 2FA_NOT_ENABLED`.
- `staySignedIn` is unreachable for coaches (`LoginRequest` has no such field) — coach refresh tokens always expire in 24h regardless of what's sent. Relevant to sizing the offline lease (§8).

**Corrected states — 5, all backend-driven:** `AuthBloc` (full Bloc). Events: `AppStarted, LoginSubmitted, TwoFactorSubmitted, SessionExpired, SessionRevoked, AccountDeactivated, LogoutRequested`.
States: `AuthUnknown → Unauthenticated({AppException? error}) → Authenticating → Requires2FA → Authenticated`. Neither a login failure nor a 2FA failure produces a *new* state — both carry their typed error on the state they were already attempted from. A failed **login** (invalid credentials, account locked, account deactivated) lands back on `Unauthenticated(error: ...)`. A failed **2FA submit** (wrong code, code already used, 2FA not enabled) stays on `Requires2FA` with the error attached — not bounced back to `Unauthenticated` — so the user can retry the code without re-entering credentials (Task 14 ratified this explicitly). `SessionRevoked`/`AccountDeactivated` (mid-session, from §7.1's refresh-failure branching) route to `Unauthenticated` after token wipe — there is no persistent "locked" app state; a revoked device just needs to log in again.

**The app's own local inactivity lock (§9.2) is a separate concern, not a sixth AuthBloc branch.** It's driven by `InactivityService` (Task 17) and layered by the router as an overlay/redirect on top of an `Authenticated` session — recoverable via quick re-auth without a new login, unlike a revoked/deactivated session. Do not conflate the two: "locked" in §9.2 means the device is idle; a backend-locked *account* is just a login-error message.

**Dropped from the plan entirely (unreachable, no backend support):** `RequiresWorkspaceSelection`/`WorkspaceSelected` event, `SubscriptionGrace`. Coach workspace selection remains out of scope because a coach belongs to a single tenant.

> **2026-11-23 Auth Hardening & Security Parity Update (`HIGH-14`, `MED-20`, `LOW-07`):**
> - **Passwordless 2FA Ticket (`HIGH-14`):** `Requires2FA` stores only the single-use `twoFactorPendingToken` issued by `POST /auth/user/login` (zero plaintext password or username retained in `AuthBloc` state). `POST /auth/user/2fa/verify` redeems `{ twoFactorPendingToken, code, staySignedIn? }`.
> - **Coach Password & Onboarding Parity (`MED-20`, `LOW-07`):** Backend now supports `User.MustChangePassword` (`mcp=true`), `RequireMfaEnrollment` (`mfa_enroll=true`), `GET /auth/user/password-policy`, `POST /auth/user/request-password-reset`, `POST /auth/user/reset-password`, `POST /auth/user/change-password`, `POST /auth/user/force-change-password`, `POST /auth/user/2fa/enable`, and `POST /auth/user/2fa/confirm`. `AuthState` models `MustChangePassword` and `RequiresMfaEnrollment`, restricting `OfflineLease` renewal and sync until onboarding gates clear; `PasswordRecoveryBloc`, `ChangePasswordBloc`, `PasswordPolicyBloc`, `MfaSetupBloc`, and `PasswordPolicyValidator` provide the foundational template layers (`AppScaffold` template routes `/login/force-change-password` and `/login/mfa-enroll`).
> - **Same-Process DB Re-Open & Offline Lease Quarantine (`MED-20`):** `DatabaseManager` manages single-flight open/close across `PurgeService.purge()` so same-process re-authentication works cleanly. `OfflineLease` is capped strictly at **24 hours** with a monotonic `last_seen_utc` clock-rollback guard; `SESSION_REVOKED` or expired-lease transitions quarantine unsynchronized `OutboxEntries` per `ownerSubject` instead of destroying pending coach edits, and resume FIFO sync once the owning coach re-authenticates.

### 7.3 Storage & device identity
- `TokenVault` over **flutter_secure_storage 11.x** — scoped keys only (`access_token`, `refresh_token`, `device_id`, `db_key`). Android Keystore-backed; iOS Keychain **`first_unlock_this_device`, set at v1 and never changed** (changing the accessibility attribute orphans existing items).
- **Doctrine: secure storage will eventually fail on some device.** Decrypt failure = treat as logged out, re-bootstrap from server. Never store anything unrecoverable in it.
- `DeviceIdentity`: UUID minted once + model/OS, sent at login; logout calls the revoke endpoint. Revoked session = **hard stop sync, wipe tokens, back to `Unauthenticated`** (P0 rule: revoked devices must not sync — not a persistent "locked" state, see §7.2's correction; the device just has to log in again).

---

## 8. Offline core

- **drift ~2.34 (SQLite)** — blueprint-constrained engine. Skeleton tables: `outbox` (operationId UUID, entity, payload, clientSequence, createdAt, attemptCount, status), `sync_state` (per-entity cursor).
- Envelope fields follow Blueprint §23 (`operationId`, `tenantId`, `clientSequence`, `attachmentRefs`, …); server dedupes on `operationId` → client-side retry is safe by design.
- **Outbox append is atomic with the domain write** — one drift transaction inside the mutation use-case. (Principle taken from PowerSync; PowerSync itself rejected: its replication path bypasses API authorization and tenant fences.)
- Sync worker: connectivity-gated, FIFO by `clientSequence`, retry with backoff, **auth-validity check before every push batch**. Conflict policy: server-wins placeholder; real per-entity policy at 2D (blueprint defines 9 conflict classes; presentation of conflicts is an Application-layer duty).
- **Offline lease:** signed `max_offline_until` refreshed on every successful sync. On expiry: refuse reads, crypto-shred (§9.4). Server revocation cannot reach an offline device — the lease is the containment. Default **7 days** (product-tunable).
- `ConnectivityBloc` app-wide online/offline signal.

## 9. Data protection & device security

### 9.1 Database encryption (from v1 — cannot be added later)
- SQLite3MultipleCiphers via `package:sqlite3` build hooks (`sqlcipher_flutter_libs` / `sqlite3_flutter_libs` are EOL).
- DB key: random 256-bit, generated on first bootstrap, held in TokenVault.
- **Runtime cipher check mandatory** at open (a plaintext build silently ignores `PRAGMA key`).
- `PRAGMA key` cannot encrypt an existing plaintext DB → shipping encrypted at v1 is the only path.
- Whole-DB encryption, never per-column (indexes/WAL/journals leak). No FTS index over sensitive notes (shadow tables retain forensic traces).

### 9.2 Inactivity lock (two tiers)
- UI tier: inactivity timer → lock screen (default lock 5 min; full re-auth 15 min — product-tunable).
- Crypto tier (the one that matters): key-use gated by platform auth where enabled. Citation basis: **NIST SP 800-124r2 §4.2.1.2** (applied app-level by deliberate analogical extension — no MASVS control exists for inactivity lock; recorded honestly).

### 9.3 Biometric key binding (scaffolding now, UX later)
- Never gate youth data on a `bool` from `local_auth` (MASTG-TEST-0327 failure pattern: callback-overwrite bypass). Binding requires a `CryptoObject` path → `biometric_storage` package, with **`androidAuthenticationValidityDuration = null` enforced in review** (setting it silently drops the CryptoObject per package source).
- Invalidation handling: `KeyPermanentlyInvalidatedException` (biometric re-enrolment etc.) = permanent → wipe ciphertext, re-bootstrap from server; `UserNotAuthenticatedException` = transient → re-prompt. Conflating them is the classic crash-loop.
- **Accepted product risk (explicit):** biometric re-enrolment can destroy the DB key → un-synced outbox data loss. Mitigation: aggressive sync cadence; risk shrinks with sync frequency.

### 9.4 Purge = crypto-shredding (NIST SP 800-88: Cryptographic Erase = Purge class; logical delete is only Clear)
Order: delete DB key from vault → clean DB close → delete DB file **+ `-wal` + `-shm`** → delete decrypted attachment caches → **verify reopen fails**. Triggers: `AUTH_ACCOUNT_DEACTIVATED`, offline-lease expiry, explicit remote wipe on next contact.

### 9.5 Screenshot/backgrounding policy
- Android: `FLAG_SECURE` **set once app-wide, never toggled** (Flutter is one window; toggling during transitions is OWASP's named failure mode).
- iOS: cover overlay on **`applicationDidEnterBackground`** (not `willResignActive` — spurious flashes on incoming calls), removed on `willEnterForeground`; snapshot is taken after `didEnterBackground` completes.
- Candidate packages `screen_protector` / `no_screenshot`: **native source not yet audited — outstanding item before adoption**; fallback is ~30 lines of our own platform-channel code.

---

## 10. Error handling

Sealed taxonomy:

```
AppException
├── NetworkException      (offline, DNS, socket)
├── TimeoutException
├── UnauthorizedException (post-refresh-failure only)
├── ForbiddenException    (permission/entitlement gate)
├── ValidationException   (422 → field-level map)
├── ConflictException     (sync conflicts, 409)
├── ServerException       (5xx)
├── StorageException      (secure-storage/DB decrypt failures)
└── UnknownException
```

- Mapping happens in exactly one place (network layer / repository boundary). Blocs receive `Result<T>`, never raw errors.
- Presentation rules: `ValidationException` → inline field errors; `NetworkException` → offline banner + queued-op reassurance (offline is a *normal state* in this app, not an error dialog); `ForbiddenException` → non-punitive explanation; `StorageException` → logged-out re-bootstrap path; everything else → retryable error surface.
- Global: `FlutterError.onError` + `PlatformDispatcher.onError` → observability slot. `ErrorWidget.builder` replaced with branded fallback.
- Localized user-facing messages from the l10n catalog keyed by exception type + backend error code; raw backend strings are never shown verbatim.

## 11. State management conventions (Bloc everywhere)

- Sealed event + sealed state classes per Bloc. Events = past-tense user intent (`LoginSubmitted`); states = nouns (`AuthAuthenticated`).
- `bloc_concurrency` mandatory: `droppable()` for submits (double-tap protection — matters for evaluations later), `restartable()` for queries.
- `SafeBloc` base (no emit after close). One `AppBlocObserver` = logging + audit/telemetry hook (the event stream is the intent log).
- View → `BlocConsumer` wrapper → body widget file convention (Deals muscle memory, kept).
- DI: get_it confined to the composition root; **constructor injection everywhere else** (get_it is not type-safe — runtime throw on unregistered type).

## 12. Routing

- **go_router ~17.5** (Flutter-team-owned). `StatefulShellRoute` bottom-nav shell.
- **Single redirect authority**: one top-level `redirect` driven by `AuthBloc` state covers all six login branches + lock screen. No per-route guards, **no `onExit` reliance** (open bug: `onExit` fires spuriously with `refreshListenable` — flutter#189578).

## 13. Theming (provisional — the design-import swap point)

- Material 3 (default), light + dark from day 1.
- `ScripeTokens` ThemeExtension holds every color/spacing/radius/typography decision; **widgets read tokens only, never raw colors**. When the external design system arrives, it lands in exactly two places: token values + widget library internals. Screens don't change.
- Provisional values from `SCRIPE-Frontend/DESIGN.md` (Relay vNext): Signal Lime `#C6FF00` (primary action/live state only — never ambient), Ink `#0D0D0E`, Void `#050506` (dark canvas), Carbon `#151719` (raised dark surface), Graphite `#3F4347`, Mineral Silver `#D7D8D6`, White, Light Canvas `#F7F8F5`, Light Subtle `#EEF0EB`, Accent Text Light `#4C6200` (brand text on light — Lime is never body text on light).
- Lime rule honored: on Lime fill, foreground is Ink, never white.
- `ColorScheme.fromSeed` cannot guarantee brand hexes → seed then override explicit slots.
- Typography: Arabic-capable font required (Roboto has no Arabic); **no positive `letterSpacing` on Arabic text**. Font choice deferred to design import; interim = system font stack.

## 14. Localization

- **gen-l10n** (first-party), `ar` + `en` ARB files.
- Every plural message carries **all six ICU categories** (`zero/one/two/few/many/other`) — the official 3-category example is grammatically wrong for Arabic (2, 3–10, 11–99).
- Numerals: **Western Arabic digits (0–9) app-wide, both locales** (D10).
- RTL: every screen reviewed in Arabic; directional imagery (pitch/tactics graphics later) mirrored deliberately via a checklist — images do not auto-mirror. Standing platform rule: switches/toggles are **LTR-pinned, never mirrored, never wrapped in a direction-forcing container**.
- CI goldens render Ahem glyphs → they verify geometry only, **never Arabic shaping**; manual RTL review remains mandatory.

## 15. General widget library (design-swap-ready)

`core/widgets`: `AppScaffold`, `AppButton` (primary/secondary/destructive), `AppTextField` (+password/OTP variants), `AppDropdown`, `AppSwitch` (LTR-pinned), `AppCard`, `AppListTile`, `AppEmptyState`, `AppErrorState`, `AppLoading` (skeleton), `AppSnackbar/Banner` (incl. offline banner), `AppDialog`, `AppAvatar`. All token-driven, all minimal-styled, all `// REDESIGN-PENDING`.

## 16. Screens (minimal placeholders, full logic)

| Screen | Logic | Visual |
|---|---|---|
| Splash | bootstrap: cipher check, token check, route decision | minimal |
| Login | 5-state auth flow (§7.2, corrected 2026-08-17), inline error-code messages, validation, ar/en | minimal |
| 2FA entry | code submit, 3 real error codes (invalid/already-used/not-enabled), error handling | minimal |
| Home shell | bottom nav, offline banner, sync status stub | minimal |
| Settings | locale switch, theme switch, logout (revoke), about/version | minimal |
| Lock screen | local inactivity re-auth (§9.2 — not a backend state, see §7.2) | minimal |

**Removed 2026-08-17** (no backend support for coaches, see §7.2): Workspace selection, Must-change-password.

## 17. Security compliance matrix (MAS-L2 target)

| Area | Control basis | Implementation |
|---|---|---|
| Token storage | MASVS-STORAGE | TokenVault scoped keys, Keystore/Keychain, no logs, `allowBackup=false` |
| DB at rest | MASVS-STORAGE | encrypted drift v1, cipher check, crypto-shred purge |
| Transport | MASVS-NETWORK | TLS-only, cleartext disabled; pinning prepared OFF (L2 decision + rotation runbook before pilot) |
| Auth | MASVS-AUTH (all tests L2) | rotating refresh, two-guard interceptor, revocation honored, 2FA modeled |
| Screenshots | MASTG-BEST-0014 (L2) | FLAG_SECURE set-once; iOS didEnterBackground overlay |
| Biometric binding | MASVS-AUTH-2 / MASTG-TEST-0327 | CryptoObject path only, validity-duration null |
| Inactivity lock | NIST SP 800-124r2 §4.2.1.2 (analogical) | two-tier lock |
| Offline containment | NIST SP 800-124r2 (wipe on missed check-in, analogical) | signed lease + shred |
| Code | MAS-R | `--obfuscate --split-debug-info`, R8; dependency audit in CI |
| Secrets | MASVS-STORAGE / house P0 | zero secrets shipped; env files gitignored |

## 18. Testing & CI

- bloc_test + mocktail. **Non-negotiable core tests:** refresh race (N concurrent 401s → exactly one refresh call), staleness-guard replay, outbox FIFO/atomicity/retry, purge verify-reopen-fails, router redirect per auth state (all six branches), TokenVault failure → logged-out path, lease expiry behavior.
- CI (GitHub Actions in this repo): `flutter analyze` (fatal-infos), `flutter test`, debug APK + no-codesign iOS build per PR.
- Goldens: alchemist later, CI-only, geometry-only (no Arabic shaping claims).

## 19. Package manifest (skeleton)

| Package | Why | Health note |
|---|---|---|
| flutter_bloc + bloc_concurrency + equatable | D2 | 9.1.1 ~15 mo stale — flip-rule recorded |
| get_it | composition root only | not type-safe; confined |
| go_router | routing | Flutter-team-owned; onExit bug avoided |
| dio | network | 5.11; QueuedInterceptor |
| drift + sqlite3 (MultipleCiphers hooks) | offline store | SQLCipher packages EOL |
| flutter_secure_storage | TokenVault | v11; failure doctrine applies |
| json_annotation/json_serializable + build_runner | models | macros cancelled; mainstream path |
| connectivity_plus | ConnectivityBloc | |
| package_info_plus, device_info_plus, uuid | device identity, about | |
| intl + flutter_localizations (gen-l10n) | l10n | intl_utils dropped |
| bloc_test, mocktail, flutter_lints | tests/lints | |
| local_auth (later UX) / biometric_storage (binding) | §9.3 | biometric_storage single-maintainer — accepted, only CryptoObject option |

Not included: firebase (nothing needs it yet; FCM later), sentry (org decision pending), dartz, hive, isar, flutter_platform_widgets, flutter_dotenv, cached_network_image (add with media), retrofit/chopper.

## 20. Edge-case matrix (must-handle, tested where automatable)

1. Launch offline with valid tokens → app usable from local store (post-bootstrap).
2. Launch offline, never bootstrapped → clear "first login needs connectivity" state.
3. Burst of parallel 401s → exactly one refresh; others replay (two guards).
4. Refresh succeeds while request in flight with old token → staleness guard replays without second refresh.
5. Token expires mid-sync batch → refresh, resume queue, no op loss/duplication (`operationId` dedupe).
6. Device revoked server-side → next contact: sync hard-stop, tokens wiped, back to `Unauthenticated` (corrected 2026-08-17 — not a persistent locked state, see §7.2).
7. `AUTH_ACCOUNT_DEACTIVATED` → logout + full crypto-shred.
8. Offline lease expires while offline → reads refused, shred, re-bootstrap on reconnect.
9. Biometric re-enrolment → key invalidated → detected as permanent → ciphertext wipe + re-bootstrap (no crash-loop).
10. Secure-storage decrypt failure (OEM bug) → logged-out path, no data-loss beyond doctrine.
11. DB opens as plaintext (bad build) → cipher check refuses to run.
12. App killed mid-outbox-write → transaction atomicity: op fully present or fully absent.
13. Device clock skewed vs server → proactive refresh uses locally-derived deadline; auth still recovers via 401 path.
14. Locale switched at runtime → full re-layout RTL↔LTR, switches stay LTR-pinned.
15. Login/2FA failure (invalid credentials, account locked, account deactivated, wrong/reused/not-enabled 2FA code) → `Unauthenticated`/`Requires2FA` with inline typed-error message, no separate screen or state (corrected 2026-08-17 — coaches are single-tenant always, no workspace switch exists; see §7.2).
16. Backgrounding on evaluation screen → iOS overlay before snapshot; Android FLAG_SECURE.
17. Double-tap submit → `droppable()` transformer, single op.
18. 422 validation → field-level errors, no generic toast.
19. Airplane-mode capture → reconnect → duplicate retry (blueprint's named offline scenario set).
20. Locked device background refresh (iOS) → Keychain `first_unlock_this_device` keeps sync viable.

## 21. Open items (tracked, not blocking skeleton)

| Item | Owner phase |
|---|---|
| ~~Coach login/refresh endpoint contract walk~~ — **done, Task 13** (see §7.2's correction) | resolved 2026-08-17 |
| Proactive refresh (`expiresAt − 90s`, §7.1) is not implemented by any task in this plan — if ever added, MUST share `RefreshInterceptor`'s single-flight guard, not call `AuthTokenRefresher.refresh()` directly, or the spurious-logout race Task 11 built two guards to prevent reappears from a third angle | when proactive refresh is prioritized |
| Exactly one `ApiClient`/`RefreshInterceptor` instance must exist app-wide (`_inFlight` is per-instance state) — verify at composition-root time | Task 20 |
| `ValidationException.fieldErrors`'s map shape doesn't fit this backend (validation failures arrive as one joined message, never field-attributed — see Task 13's `ErrorMapper.nonFieldErrorsKey` workaround); consider a real `message: String?` field on `ValidationException` | when validation-error rendering is built (2D or Task 21 follow-up) |
| No iOS build gate exists anywhere in this plan — not locally (no Xcode on this Windows dev machine) and not in CI (Task 2's GitHub Actions workflow only builds the Android debug APK). Native iOS code (Task 17's `AppDelegate.swift`, future Xcode flavor/scheme work) is written carefully against real SDK source but has never actually compiled | whoever gets Mac/CI access first — add an Xcode-runner CI job or a Mac-based manual check before shipping any iOS build |
| **Arabic `letterSpacing` is not actually enforced.** §13 states the rule plainly ("no positive `letterSpacing` on Arabic text" — positive tracking breaks the cursive joins Arabic script depends on), but no `TextTheme` or `letterSpacing` override exists anywhere in `AppTheme`/`ScripeTokens`, so Material 3's own defaults — which carry positive tracking on most text styles — apply to the app's first-class RTL locale today. **This is not the same open item as "font choice deferred to design import"**: a font swap changes which glyphs are drawn, not the tracking applied between them, so this rule stays unenforced no matter which font arrives. It needs a locale-aware `TextTheme` (or a token-level tracking value that is zeroed for `ar`) in the theme layer | design system import — must be closed *as part of* it, not assumed by it |
| **`SettingsView`'s theme selector is a raw `SegmentedButton<ThemeMode>`** — the only UI control across the six screens not built from the general widget library, which §2 requires ("built exclusively from the general widget library so the design import is a token/widget swap, not a rewrite") and §15 enumerates. Closing it means adding an `AppSegmentedControl` (or equivalent) to `core/widgets` and swapping the call site; deliberately not done in the final-review fix wave, since inventing a library widget's API under a fix wave is how a design-swap seam gets a shape nobody chose | Task 18 follow-up, before the design import |
| **`NoopSyncService` is what production DI registers** (`lib/core/di/injection.dart`), so every `OutboxWorker` behavior in the app today — and every one its tests exercise — runs against a stand-in that reports every batch pushed and every session valid. Distinct from the media/attachments row below and from §20.5/§20.19's "feature not yet built" deferrals, because this one has a **failure mode, not just a gap**: the moment anything writes to the outbox, the worker will mark those rows synced against a no-op and the mutation vanishes silently. The real `SyncService` must therefore land **before 2D's first outbox write**, not merely during 2D | 2D — sequencing constraint, first task |
| **Test-double duplication across the suite** — `MockAuthBloc` is redeclared in 6 files, `MockTokenVault` in 5 (under two incompatible stubbing models), `_FakeAdapter` in 4 (under two incompatible signatures), and the `MaterialApp` + theme + l10n widget harness is reimplemented in 8. Consolidating into `test/support/` was deliberately **not** done in the final-review fix wave: it would touch tests belonging to many already-closed tasks for a non-blocking cleanup, which is exactly the kind of broad, low-signal churn a fix wave should not absorb. Do it as its own change, sequenced before 2D adds a second wave of feature tests on top of the duplication | before 2D |
| Media/attachments architecture (`attachmentRefs`, offline capture, encrypted staging, resumable upload) | 2D |
| Cert-pinning ON + rotation runbook | pre-pilot (L2) |
| Design system import (external delivery) | on arrival — lands in tokens + widget library only |
| Sentry/crash reporting under SCRIPE org account | ops decision |
| `screen_protector`/`no_screenshot` native-source audit vs own platform channel | before adoption |
| Inactivity/lease durations product sign-off (5 min / 15 min / 7 days defaults) | product |
| NIST SP 800-88 citation refresh to Rev. 2 | docs hygiene |

## 21.1 Forward notes from the final whole-branch review's fix wave (2026-08-17)

- **iOS is now un-runnable without a flavor scheme, and this is a hard prerequisite, not a nice-to-have.** `AppConfig` (I2 fix) hard-stops on `BootstrapErrorView` when `appFlavor` is null, which it always is on iOS today since `ios/Runner.xcodeproj/xcshareddata/xcschemes/` has only the default `Runner` scheme — no dev/stg/prod. iOS has never been compiled on this machine anyway (see the existing "no iOS build gate" row above), but whoever picks up iOS flavor/scheme work must know the app cannot boot at all until those schemes exist, not just that flavors are "future work."
- **The `AppDatabase` singleton has no re-open path after a purge.** `PurgeService.purge()` closes and deletes the database; `configureDependencies` registers `AppDatabase` once with no mechanism to reconstruct it if a coach logs back in after a mid-session `AccountDeactivated`/`SessionRevoked` purge. Pre-existing (the expired-lease cold-start path already reached this), but the AUTH_ACCOUNT_DEACTIVATED fix now makes it reachable mid-session, which is a much likelier real-world trigger. Must be closed before 2D's first real DB read — a coach re-authenticating post-purge should get a freshly opened database, not a dead handle.

## 22. Deviations record

- **D5**: Blueprint §22 "Application: Use cases…" implemented as mutation-only use-case commands (ratified 2026-08-16).
- **`AppConfig` fails closed on misconfiguration, and cross-checks `appFlavor` (2026-08-17, final-review fix wave).** §3 says flavors are "selected with `--flavor`, read in Dart via `appFlavor`" and configured "per-flavor via `--dart-define-from-file`" — but it never said what happens when those two disagree, and the original implementation's answer was "nothing". `String.fromEnvironment('API_BASE_URL')` with no `defaultValue` cannot distinguish "not defined" from "defined as empty", so a build with a forgotten `--dart-define-from-file` launched normally and failed only at its first request, as a generic connectivity error on a coach's device; and nothing anywhere compared the `FLAVOR` dart-define against Flutter's own `appFlavor`, so `--flavor prod --dart-define-from-file=env/dev.json` would have shipped a store-signed production build pointed at the dev backend, silently. `AppConfig.validated()` now throws on both, and `bootstrap()` takes the config as a *factory* rather than a value so the throw lands inside its existing `try` and renders `BootstrapErrorView` — the same hard-stop treatment §9.1's `CIPHER_MISSING` already gets, on the same reasoning (a foundation-level guarantee that cannot be honored is a stop, not a degraded mode). A `null` `appFlavor` (no `--flavor` passed at all) is treated as a mismatch, not a default: §3 makes flavors mandatory and the Android product flavors make an unflavored Gradle build impossible anyway.
- **`AccountDeactivated` is dispatched from `RefreshInterceptor`, including on a request's own 401 (2026-08-17, final-review fix wave).** §7.1's error-code branching said `AUTH_ACCOUNT_DEACTIVATED` → "hard logout + full local purge (§9.4)" without naming what performs the dispatch, and the implementation ended up with nobody doing it — `AuthBloc.AccountDeactivated` existed, was handled, and was tested, but no code path in `lib/` raised it. It is now raised by a dedicated `RefreshInterceptor` callback from **both** arrival points: a refresh that fails with the code, and (the commoner case, which §7.1's wording did not anticipate) an ordinary request 401-ing with it while its access token is still inside its lifetime. Because the second of those fires per-request, `AuthBloc`'s handler is `droppable()` so a concurrent burst collapses to one purge; `AppStarted` got the same transformer for the same reason (it is dispatched twice by design and can also reach `PurgeService.purge()` on an expired-lease cold start).
- **§7.2 correction (2026-08-17):** the original "6-branch login state machine" was based on the deep-research report's read of the Identity module's *admin* login flow, not the coach-facing one. Task 13's implementation (and an independent second review) traced the real coach contract from `UserAuthController` down through the command handlers to the response DTOs and found `mustChangePassword`/`subscriptionStatus`/`requiresWorkspaceSelection` are admin-only in practice (every assignment site in the backend is admin code) and `isLocked`/`isDisabled` don't exist as response fields at all. Corrected to 5 states, all backend-verified — see §7.2. This is a factual correction (what the backend actually supports), not a design tradeoff between two valid options, so it was applied directly rather than held for a design decision; recorded here for full traceability. Dropped: `RequiresWorkspaceSelection`/`WorkspaceSelected`, `MustChangePassword`/`PasswordChangeSubmitted`, `SubscriptionGrace`, the `/login/workspace` and `/login/change-password` routes, and their screens.
