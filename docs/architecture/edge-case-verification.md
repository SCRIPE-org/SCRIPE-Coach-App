# Edge-case verification map

Maps every item in the architecture design spec's edge-case matrix
(`docs/architecture/2026-08-16-coach-app-architecture-design.md` §20, "Edge-case matrix
(must-handle, tested where automatable)") to where it actually lands in this codebase:
a real, currently-passing test, or an honest "manual/deferred" with the reason.

Regenerate/re-check this map whenever §20 changes or a cited test file is renamed —
the citations below are exact file paths and test-description strings as of this task,
not paraphrases.

Status legend: **Automated** = covered by a currently-passing `flutter test`. **Partial**
= automated coverage exists but does not close the full scenario as worded. **Manual /
deferred** = no automated test exists, with the concrete reason why (feature not yet
implemented, requires real hardware, etc.) — not a placeholder, a real statement of what
is and isn't verified today.

| # | Edge case (§20) | Status | Evidence |
|---|---|---|---|
| 1 | Launch offline with valid tokens → app usable from local store (post-bootstrap). | Automated | `test/core/auth/auth_bloc_test.dart` — `AppStarted` group, *"a session already in the vault, with an active lease, resolves straight to Authenticated"*. Resolves purely from `TokenVault` + `OfflineLease`, no network call involved, proving the app becomes usable from local state alone. |
| 2 | Launch offline, never bootstrapped → clear "first login needs connectivity" state. | Partial | `test/core/auth/auth_bloc_test.dart` — `AppStarted` group, *"no session in the vault resolves to Unauthenticated..."* (routes to the login screen when nothing is local) + `test/features/auth/presentation/auth_error_messages_test.dart` — *"NetworkException -> errorNetwork"* (the message shown if login is then attempted with no connectivity). There is no distinct, purpose-built "first login needs connectivity" copy/state in this skeleton — a login attempt with no connectivity currently surfaces the same generic network-error string as any other network failure. Distinguishing that case with dedicated copy is unbuilt, not just untested. |
| 3 | Burst of parallel 401s → exactly one refresh; others replay (two guards). | Automated | `test/core/network/refresh_interceptor_test.dart` — `single-flight guard` group, *"a burst of concurrent 401s triggers exactly one refresh"*. |
| 4 | Refresh succeeds while request in flight with old token → staleness guard replays without second refresh. | Automated | `test/core/network/refresh_interceptor_test.dart` — `staleness guard` group, *"replays without refreshing when the vault already rotated"*. |
| 5 | Token expires mid-sync batch → refresh, resume queue, no op loss/duplication (`operationId` dedupe). | Manual / deferred (feature not yet built) | `SyncService` (`lib/core/sync/sync_service.dart`) is currently a seam with a `NoopSyncService` stand-in — its own doc comment states the real HTTP-backed implementation, including making each queued operation idempotent via `operationId`, "is deferred to Phase 2D's Football Intelligence work". The client-side plumbing this scenario depends on (`operationId` generation, monotonic `clientSequence`, atomic outbox append) is built and tested (`test/core/sync/mutation_command_test.dart`), but "token expires mid-batch → refresh → resume with no loss/duplication" cannot be exercised until the real sync HTTP layer exists to expire a token against. |
| 6 | Device revoked server-side → next contact: sync hard-stop, tokens wiped, back to `Unauthenticated`. | Automated | `test/core/sync/outbox_worker_test.dart` — `revoked session (P0: revoked-device syncing)` group (sync hard-stop: `isSessionValid() == false` results in zero `pushBatch` calls, re-checked on every drain) + `test/core/auth/auth_bloc_test.dart` — `SessionExpired / SessionRevoked` group, *"SessionRevoked routes an authenticated session back to Unauthenticated"*. |
| 7 | `AUTH_ACCOUNT_DEACTIVATED` → logout + full crypto-shred. | Automated (end to end as of the final-review fix wave — see note below) | `test/core/network/refresh_interceptor_test.dart` — `AUTH_ACCOUNT_DEACTIVATED -> crypto-shred, end to end` group, *"a deactivated-account refresh failure reaches PurgeService.purge() through the same wiring injection.dart uses"* (drives a real `AuthBloc` from a real 401, asserts `purge()` is called) + the two unit halves it joins: `test/core/network/refresh_interceptor_test.dart` — *"a deactivated account raises the purge signal, not the expiry one"* and *"AUTH_ACCOUNT_DEACTIVATED on the original 401 skips refresh, wipes the session and still raises the purge signal"*, and `test/core/auth/auth_bloc_test.dart` — `AccountDeactivated` group (*"crypto-shreds local data via PurgeService before landing on Unauthenticated"*, *"a burst of AccountDeactivated events collapses into ONE purge (droppable)"*). |
| 8 | Offline lease expires while offline → reads refused, shred, re-bootstrap on reconnect. | Automated | `test/core/auth/auth_bloc_test.dart` — `AppStarted` group, *"a session restored from the vault with an EXPIRED offline lease purges local data and resolves to Unauthenticated"* + `test/core/sync/offline_lease_test.dart` — `check` group (active/expired boundary, including the exact-horizon boundary case and fail-closed-on-unreadable-storage case). |
| 9 | Biometric re-enrolment → key invalidated → detected as permanent → ciphertext wipe + re-bootstrap (no crash-loop). | Manual / deferred (feature not yet built) | Biometric binding is explicitly out of scope for this skeleton (spec §2, "Out of scope: ... biometrics UX flows beyond key-binding scaffolding"). Neither `local_auth` nor `biometric_storage` is a dependency yet (`pubspec.yaml`; both appear only in the design spec's §19 dependency table, marked "(later UX)" / "(binding)"). There is no biometric-key code in `lib/` to test. |
| 10 | Secure-storage decrypt failure (OEM bug) → logged-out path, no data-loss beyond doctrine. | Automated | `test/core/auth/token_vault_test.dart` — `readSession` group, *"returns null and clears when storage decrypt fails"*. |
| 11 | DB opens as plaintext (bad build) → cipher check refuses to run. | Automated | `test/core/db/app_database_test.dart` — `DatabaseOpener.open` group, *"throws StorageException(CIPHER_MISSING) when the probe reports no cipher"*, plus *"RealCipherProbe reports the cipher genuinely active against the real SQLite3MultipleCiphers connection..."* (proves the cipher-capable build is actually resolved, not just mocked). |
| 12 | App killed mid-outbox-write → transaction atomicity: op fully present or fully absent. | Automated | `test/core/sync/mutation_command_test.dart` — `MutationCommand.execute` group, *"performDomainWrite throwing rolls back both the domain row and the outbox row (atomicity)"*. The interruption is simulated via a thrown exception inside the same `db.transaction()` block a real process kill would interrupt, not a literal process-kill harness — SQLite's transaction semantics make the two equivalent for the atomicity guarantee under test. |
| 13 | Device clock skewed vs server → proactive refresh uses locally-derived deadline; auth still recovers via 401 path. | Manual / deferred (feature not yet built) | Proactive refresh (`expiresAt − 90s`) "is not implemented by any task in this plan" (spec §21 open items) — there is no locally-derived-deadline logic in the codebase to exercise a clock-skew scenario against. The fallback half of this item ("auth still recovers via 401 path") is generically covered by `test/core/network/refresh_interceptor_test.dart`'s 401-triggered refresh tests, but no test targets clock skew specifically. |
| 14 | Locale switched at runtime → full re-layout RTL↔LTR, switches stay LTR-pinned. | Automated | `test/app/scripe_coach_app_test.dart` — *"selecting Arabic on LocaleBloc flips the whole app's Directionality to rtl, via the real ScripeCoachApp.locale/MaterialApp.router wiring"* (asserts `Directionality.of(...)` flips ltr→rtl through the production seam) + `test/core/widgets/app_switch_test.dart` — `AppSwitch LTR-pinning (standing product rule)` group + `test/features/settings/locale_bloc_test.dart` for the bloc-level persistence/switching logic underneath. |
| 15 | Login/2FA failure (invalid credentials, account locked, account deactivated, wrong/reused/not-enabled 2FA code) → `Unauthenticated`/`Requires2FA` with inline typed-error message, no separate screen or state. | Automated | `test/core/auth/auth_bloc_test.dart` — `LoginSubmitted` group (`AUTH_INVALID_CREDENTIALS`, `AUTH_ACCOUNT_LOCKED`, `AUTH_ACCOUNT_DEACTIVATED`-at-login-time) and `TwoFactorSubmitted` group (`2FA_INVALID_CODE`, `2FA_CODE_ALREADY_USED`, `2FA_NOT_ENABLED` — all stay on `Requires2FA`, not bounced back to a separate screen) + `test/features/auth/presentation/auth_error_messages_test.dart` (typed code → localized inline string mapping for every one of those codes) + `test/features/auth/presentation/login_view_test.dart` (*"renders the localized message inline, not the raw backend code or a raw backend string"*). |
| 16 | Backgrounding on evaluation screen → iOS overlay before snapshot; Android `FLAG_SECURE`. | Manual / deferred (requires a real device) | Implemented as native, unconditional, whole-app protection — Android sets `FLAG_SECURE` once in `MainActivity.onCreate`; iOS `AppDelegate` adds/removes an opaque cover view on `applicationDidEnterBackground`/`applicationWillEnterForeground` (see `lib/core/device/screen_privacy.dart` doc comment for the design rationale, plus `android/app/src/main/kotlin/com/scripe/coach/MainActivity.kt` and `ios/Runner/AppDelegate.swift`). No evaluation screen exists yet in this skeleton (a Phase 2D feature) and native platform channel behavior cannot be exercised under `flutter test` (there is no `screen_privacy_test.dart`) — this needs a real device or emulator, screenshot/recording attempt, and (for iOS) a build that has never actually compiled on this dev machine (see README's iOS note). |
| 17 | Double-tap submit → `droppable()` transformer, single op. | Automated | `test/core/auth/auth_bloc_test.dart` — `LoginSubmitted` group, *"a second LoginSubmitted fired while the first is still in flight is dropped -- AuthApi.login is called exactly once (droppable)"* + `TwoFactorSubmitted` group, *"a second TwoFactorSubmitted fired while the first is still in flight is dropped..."*. |
| 18 | 422 validation → field-level errors, no generic toast. | Automated | `test/core/network/error_mapper_test.dart` — `422 -> ValidationException field-error parsing` group and the 422 case in `ErrorMapper.map -- accepts a raw Response directly` group (including the real backend's joined-message-not-field-map shape, per Task 13's finding) + `test/features/auth/presentation/auth_error_messages_test.dart` (2FA validation codes render their specific inline string via `authErrorMessage`, not a generic toast). |
| 19 | Airplane-mode capture → reconnect → duplicate retry (blueprint's named offline scenario set). | Manual / deferred (feature not yet built) | Same root cause as item 5: true duplicate-retry suppression relies on the real HTTP sync layer's backend `operationId` idempotency, which doesn't exist yet (`NoopSyncService` stand-in, Phase 2D). The client-side half already covered: `test/core/sync/outbox_worker_test.dart`'s `offline` group (nothing is pushed while offline) and its failure-handling tests (a failed batch is left pending for retry, never re-enqueued/duplicated client-side) plus `test/core/sync/connectivity_bloc_test.dart` for the online/offline transitions that trigger a drain. The full "capture offline → reconnect → backend correctly discards the duplicate" scenario needs the real sync HTTP layer. |
| 20 | Locked device background refresh (iOS) → Keychain `first_unlock_this_device` keeps sync viable. | Manual / deferred (requires a real device) | Implemented at `lib/core/auth/token_vault.dart:122-124` — `TokenVault.iosOptions` sets `accessibility: KeychainAccessibility.first_unlock_this_device`, with a doc comment explaining why. Unlike the equivalent Android option (`test/core/auth/token_vault_test.dart` — `platform options` group asserts `androidOptions.toMap()['resetOnError'] == 'false'`), there is no analogous static-value assertion for `iosOptions` yet, and the actual behavior this item describes (a background token refresh succeeding while the device is locked) can only be observed on a real, locked iOS device — it cannot run under `flutter test` and this dev machine has no iOS build gate at all (see spec §21, README's iOS note). |

### Note on row 7 (corrected during the final whole-branch review)

This row previously claimed "Automated" on the strength of the `AuthBloc` unit
test alone — and that claim was **wrong**, in the specific way that asserting on
two halves separately can be. `RefreshInterceptor` had a passing test proving it
stayed *quiet* on the deactivated branch; `AuthBloc` had a passing test proving
`AccountDeactivated` crypto-shreds. Nothing in `lib/` connected them: nothing
outside `test/` ever dispatched `AccountDeactivated`, so on a real device a
deactivated account produced a typed error and **no purge at all**. Both unit
tests were green throughout.

The fix wired a second `RefreshInterceptor` callback (`onAccountDeactivated`) to
`AuthBloc.add(const AccountDeactivated())` in `lib/core/di/injection.dart`, fired
from both places the backend code can arrive (the original request's 401 and a
refresh that fails with it), and added the end-to-end test cited above so the
join itself — not just its two ends — is what this row rests on.

## Summary

- **Automated:** 13 of 20 (#1, #3, #4, #6, #7, #8, #10, #11, #12, #14, #15, #17, #18)
- **Partial:** 1 of 20 (#2 — routing is tested, the "needs connectivity" copy itself doesn't exist yet)
- **Manual / deferred:** 6 of 20 (#5, #9, #13, #16, #19, #20)

Every "manual/deferred" row above deferred for one of exactly two reasons, stated per
row rather than as a blanket excuse:

1. **Feature not yet built in this skeleton** (#5, #9, #13, #19) — the real HTTP sync
   layer (#5, #19), biometric binding (#9), and proactive refresh (#13) are all recorded,
   named deferrals in the architecture spec itself (§2 "Out of scope" / §21 "Open
   items"), not gaps discovered here.
2. **Requires a real device** (#16, #20) — native platform behavior (screenshot
   protection, locked-Keychain background refresh) that `flutter test`'s host
   environment cannot exercise regardless of how the code is written.
