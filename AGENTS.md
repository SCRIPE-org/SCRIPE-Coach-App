# AGENTS.md — SCRIPE Coach App

> **Authoritative repo governance.** This file is standalone — everything an agent needs to
> work in this repo is either here or in a file physically committed to this repo. If you
> cloned only `SCRIPE-Coach-App` (no sibling `SCRIPE-Backend`/`SCRIPE-Frontend`/`SCRIPE-Vertical`
> repos, no parent `SCRIPE` monorepo), this file still works. Where something genuinely
> depends on those siblings, it's called out explicitly under **§11 Standalone-clone caveats**
> — don't assume access you don't have.
>
> `CLAUDE.md` in this repo is a Claude-specific adapter, subordinate to this file. Read this
> file first.

---

## 0. What this repo is

**SCRIPE Coach App** — the Flutter mobile client (Android + iOS) for coaches, part of the
SCRIPE Sports Operations OS product family (Venue / Academy / Football Intelligence). This
specific app is the Football Intelligence pack's field-side mobile workspace: today's
sessions, rosters, attendance, quick/detailed evaluations, the tactical/formation board,
Position Trials with explainable Position Fit, development plans, and offline-first sync
with conflict recovery.

**Current state:** a complete, reviewed application **skeleton** — full core foundation
(network, auth/session, offline core, device security, DI, routing, theming, l10n, error
handling, observability, general widget library) plus functional-but-unstyled placeholder
screens. No 2D feature screens (attendance, evaluations, tactical board, trials, etc.) are
built yet — but their complete product/UX specification already exists, see §4.

**Do not trust any status claim frozen in prose** (including in this file). Verify against:
```bash
git log --oneline -20
git status --short
```
and read `docs/plans/2026-08-16-skeleton-implementation-plan.md`'s task checkboxes — every
task's commits are real git history, not a claim.

---

## 1. Start order

Before changing anything:

1. Read this file (`AGENTS.md`) in full.
2. Read `CLAUDE.md` if you are Claude / Claude Code.
3. Read `docs/architecture/2026-08-16-coach-app-architecture-design.md` — the binding
   architecture spec. It has been corrected multiple times as real facts were discovered
   (search for "corrected 2026-08-17" — those sections override the original text they
   replaced; the whole document reflects current ground truth, not a historical snapshot).
4. Read `docs/plans/2026-08-16-skeleton-implementation-plan.md` for what's actually built,
   task by task.
5. **If your task touches any 2D feature** (attendance, sessions, tactical board, evaluations,
   trials, development plans, sync/conflict UI) — read §4 before writing any code. A complete,
   approved product spec already exists; do not redesign from the backend blueprint alone.
6. Inspect current repo state (`git status`, `git log`) before assuming where things stand.
7. Read `docs/architecture/known-issues.md` for diagnosed environment defects before
   re-diagnosing something already understood.

---

## 2. Product context

SCRIPE is a modular, multi-tenant **Sports Operations OS**: Venue (facility/booking),
Academy (multi-sport operations), and **Football Intelligence** (football-specific coach
intelligence — this app's domain). A tenant can run any combination of these packs.

This app serves the **coach** persona specifically — not operational users, not academy staff. That
distinction has real, verified consequences (see §5): the coach-facing backend surface is
deliberately narrower than the operational-user one, and assuming feature parity with operational user
flows has already caused one major rework in this codebase (§5).

---

## 3. Architecture

### 3.1 Layering (binding — Football Intelligence blueprint §22, preserved in
`docs/architecture/football-intelligence-blueprint-excerpt.md` for standalone reference)

| Layer | Responsibilities | Folder |
|---|---|---|
| Presentation | Screens, widgets, Blocs | `features/*/presentation`, `core/widgets` |
| Application | Mutation use-case commands, local validation, orchestration, conflict presentation | `features/*/application`, `core/sync` |
| Domain | Offline entities, operation commands, state rules, value objects | `features/*/domain`, `core/errors` |
| Data | drift store, API client, sync engine, mappers | `features/*/data`, `core/network`, `core/db` |
| Infrastructure | Device registration, connectivity, secure storage, telemetry, crash reporting | `core/auth`, `core/device`, `core/observability` |

Rules:
- Blocs never touch dio or drift directly.
- Every **mutation** goes through a `MutationCommand` (`lib/core/sync/mutation_command.dart`)
  that wraps the domain write + outbox append in **one atomic drift transaction**. This is
  the single most important correctness property in the offline layer — do not write a
  mutation path that bypasses it.
- Reads: Bloc → repository directly (no ceremony use-case class for trivial queries — this
  is a deliberate, scoped interpretation of the blueprint's "Application: Use cases" line,
  recorded as decision D5 in the architecture spec).

### 3.2 Tech stack

Flutter (stable) / Dart. **flutter_bloc** (Bloc everywhere, not just Cubit — every screen's
user intent is a typed event; the event stream doubles as an audit/intent log via
`AppBlocObserver`). **dio** for networking with a two-guard token-refresh interceptor
(`lib/core/network/refresh_interceptor.dart` — read its doc comment before touching it, it
protects against a real backend race, see §5). **drift** (SQLite) for offline storage,
encrypted from v1 via SQLite3MultipleCiphers. **go_router** with a single top-level
redirect authority. **get_it** confined to `lib/core/di/` only — constructor injection
everywhere else. Material 3 + a token-driven theme (`ScripeTokens`,
`lib/core/theme/scripe_tokens.dart`) as the design-import swap point — **see §4, real design
tokens now exist and supersede the provisional values currently in that file.**

### 3.3 Folder structure

```
lib/
├── app/            # ScripeCoachApp, bootstrap, AppBlocObserver, composition root output
├── core/
│   ├── network/    # ApiClient, interceptors (auth, refresh, retry, logging)
│   ├── auth/       # AuthBloc, TokenVault, session models
│   ├── device/     # InactivityService, ScreenPrivacy
│   ├── db/         # drift database, outbox + sync_state tables, cipher check, purge
│   ├── sync/        # MutationCommand, ConnectivityBloc, OutboxWorker, OfflineLease
│   ├── di/         # get_it composition root — ONLY get_it usage allowed here
│   ├── router/     # go_router, single redirect authority
│   ├── theme/      # ScripeTokens ThemeExtension
│   ├── l10n/       # arb files (ar, en), gen-l10n config
│   ├── errors/     # sealed AppException tree, Result<T>
│   ├── observability/  # redacting logger, crash-reporting slot, audit hook
│   └── widgets/    # general widget library (token-driven)
└── features/
    ├── auth/       # data / domain / application / presentation
    ├── home/
    └── settings/
```

### 3.4 Coding conventions (Bloc, DI/SOLID, l10n) — binding, not optional style

These are enforced by the codebase today, not aspirational. Match them exactly rather than
introducing a parallel style.

**Bloc:**
- Every bloc extends `SafeBloc<Event, State>` (`lib/core/auth/safe_bloc.dart`), never `Bloc`
  directly — it overrides `emit` to no-op after close instead of throwing, closing a real
  "emit after close" crash class. If you write a new bloc and it extends `Bloc`, that's wrong.
- Events and States are `sealed class ... extends Equatable` (see `auth_event.dart`,
  `auth_state.dart`) — never a loose class hierarchy or an enum-with-payload workaround.
  Sealed lets the compiler force exhaustive handling in every `switch`.
- Every event handler declares an explicit `transformer:` — `droppable()` is the default for
  anything triggered by a tappable button or app-lifecycle event (prevents double-submit /
  duplicate-dispatch races; see `auth_bloc.dart`'s doc comments for the concrete reasoning
  per event). Don't leave a handler on the bloc_concurrency default without deciding — a
  handler with no transformer argument silently gets `concurrent()`, which is almost never
  what a mutation-triggering event wants.
- Screen structure is a three-file split, not one fat widget: `<name>_view.dart` (the
  `StatelessWidget`/route entry, wraps `BlocProvider`), a `BlocConsumer`/`BlocBuilder` inside
  it, and `widgets/<name>_view_body.dart` (the actual layout, takes `state` as a plain
  constructor argument — no bloc access inside the body). See
  `features/auth/presentation/views/login_view.dart` +
  `views/widgets/login_view_body.dart` for the canonical shape. This keeps the body testable
  with a `pumpWidget` and a literal state value, no bloc/mocking required.
- `AppBlocObserver` (`lib/app/app_bloc_observer.dart`) is registered once, in `bootstrap.dart`.
  Its event/transition stream doubles as the audit trail for user-intent — don't build a
  parallel logging path for the same thing.

**Dependency inversion / SOLID:** `get_it` lives only in `lib/core/di/` (§3.2) — that's the
one place allowed to know a concrete implementation exists. Everywhere else depends on an
`abstract class`/`abstract interface class` and receives its implementation via constructor
injection: `AuthTokenRefresher` (interface) / `HttpAuthTokenRefresher` (impl), `SyncService` /
`NoopSyncService`, `CrashReporter`, `KeyValueStore`, `CipherProbe` are the existing examples —
follow that shape for any new cross-cutting capability rather than a concrete class referenced
directly from a Bloc or use-case command. This is the Dependency Inversion Principle applied
literally, and it's what makes `bloc_test` possible without a real backend/database in the
loop. Single-responsibility follows from §3.1's layering — a Bloc that reaches into dio/drift
directly, or a repository/API class that also contains presentation logic, is a layering
violation, not a style nit (see §3.1's rules for the specific "Blocs never touch dio or drift
directly" line). There is no separate `Repository` base class or naming convention beyond
this — don't invent a `FooRepository` suffix pattern that isn't already established for a
given feature; match `AuthApi`'s shape (a plain data-access class the Bloc/use-case command
depends on) unless the abstraction genuinely needs a swappable implementation, in which case
follow the `AuthTokenRefresher` interface-plus-impl shape above.

**Localization (`lib/core/l10n/`, `ar` + `en` — see §4.2 for voice/content rules, this is the
mechanical/coding side):**
- Every user-facing string goes through `AppLocalizations` (gen-l10n from
  `lib/core/l10n/arb/*.arb`) — no bare string literals in `Text(...)`. Both `.arb` files must
  stay in exact key parity; a key added to `app_en.arb` without its `app_ar.arb` counterpart
  is a broken build for Arabic users, not a follow-up task.
- Plurals use all **six** ICU categories (`zero`, `one`, `two`, `few`, `many`, `other`) in
  Arabic — not the English three-category (`one`/`other`, sometimes `zero`) shortcut. Arabic
  plural rules are genuinely six-way; under-specifying silently falls back to `other` for
  forms you didn't write, which reads as broken grammar to native speakers, not a missing
  edge case.
- Numerals are **Western Arabic digits (0–9) in both locales, always** — this app deliberately
  does not rely on `intl`'s locale-driven digit substitution (see spec D10 for why: Arabic-Indic
  digits read as a bug to this app's actual users, not a localization win).
- `AppSwitch`/toggle widgets stay **LTR-pinned in both locales** — never mirrored, never
  wrapped in a `Directionality`-forcing container to force the flip. This is the one
  deliberate RTL exception in the whole app; everything else (padding, alignment, icon
  direction, layout order) does mirror LTR↔RTL normally.
- Golden tests render Ahem glyphs (layout geometry only, never real Arabic shaping) — manual
  RTL review is mandatory for any UI change; see the README's RTL review checklist for the
  actual steps.

---

## 4. Design system & product specification — READ BEFORE BUILDING ANY SCREEN

**`SCRIPE Coach App Design-handoff/scripe-coach-app-design/project/`** contains a complete,
independently-approved design artifact for this exact app, built through an extensive
screen-by-screen design process separate from this Flutter codebase's own history. Two
things live there, and both are authoritative:

### 4.1 The product/UX specification

`.../project/CLAUDE.md` (yes, another `CLAUDE.md` — it governs that subfolder's own
interactive-prototype project, it does not conflict with this file) is a **50-entry decision
log** covering, screen by screen: Today, sessions, attendance (exception-first workflow,
policy-per-academy, corrections), the tactical/formation board (live capture, segments,
substitutions, undo), Quick and Detailed Evaluation (metric scales, evidence, autosave,
corrections), Position Trial (readiness, evidence, coverage, Fit), the human review/decision
workflow, Fixed Position baseline and development plans, sync/conflict recovery, and the
full app shell (navigation, deep links, permissions). Every decision has been verified
against real device widths, RTL, light/dark, and accessibility scans, with dozens of
component-level defects cataloged against the design system's own React implementation.

**Before building any 2D screen, read that file's own governing rules and the relevant
decision entries.** Do not redesign a workflow from the backend blueprint's brief section
headers alone — the actual UX has already been decided, argued through, and hardened
against real edge cases (idempotency races, RTL bidi bugs, stale-data ordering, permission
revocation mid-task). Reinventing it wastes the work and risks reintroducing bugs that were
already found and fixed there.

### 4.2 The design system

`.../project/_ds/scripe-mobile-<id>/` is a real, finished **SCRIPE-Mobile design system** —
tokens, a React/CSS component library, and brand guidelines. Its `readme.md` is the
authoritative visual specification. Key facts that **override** this Flutter repo's current
provisional values:

- **Palette:** Signal Lime `#C6FF00` (primary action/selection/review-readiness — Ink text on
  Lime fill, never white), light canvas **Stone** `#EFEDE8` (not the provisional `#F7F8F5`),
  dark canvas **Ink** `#0B0D12` with **Charcoal** elevation steps `#12141A → #1A1D22 →
  #23262D` (not the provisional Void `#050506`/Carbon `#151719`). `lib/core/theme/scripe_tokens.dart`
  and `app_theme.dart` currently hold placeholder hex values from before this design system
  existed — **update them from `tokens/colors.css` in that folder before shipping any real
  screen**, and treat this as the literal design-import swap point the skeleton's Task 6 was
  built to receive.
- **Typography:** IBM Plex Sans (EN) / IBM Plex Sans Arabic (AR) / IBM Plex Mono (every
  measurement, time, count, code — mono tabular figures). This resolves the open item in
  `docs/architecture/2026-08-16-coach-app-architecture-design.md` §21 about missing Arabic
  typography rules.
- **Component catalog + cataloged defects:** the readme lists every component
  (Button/TextInput/Select/AttendanceControl/RatingScale/SessionCard/SyncStatusPill/etc.)
  and the `CLAUDE.md` decision log documents real defects found in each one during
  implementation (e.g. `AttendanceControl` has no Excused state and must be hand-built to
  match the approved model; `RatingScale` cannot express N/O + N/A separately; interactive
  targets must be a real 44px, several DS defaults render smaller). **These are semantic
  gaps, not just CSS bugs** — when you build the Flutter-native equivalent of any of these
  components, check the corresponding decision entry first so you build the *approved*
  behavior, not the DS default's limitation.
- **Voice/content rules:** calm, operational, sentence case, no exclamation marks/emoji/hype;
  state is always explicit ("Saved on this device", never "Something went wrong"); evidence
  language preserves uncertainty ("High fit based on current evidence", never "perfect fit"
  or "AI-selected"); Western digits in both EN and AR; RTL mirrors chrome but never the pitch,
  logo, or digits.

This is not a "future nice-to-have" — it is the actual design system, already finished, sitting
in this repo. Treat §4.1 and §4.2 as higher-priority reading than re-deriving UX from the
backend blueprint.

---

## 5. Auth model — verified against real backend, not assumed

**The coach-facing login flow has exactly 5 states, not 6.** An earlier version of this
project's own architecture spec assumed a 6-branch state machine (2FA, workspace selection,
must-change-password, subscription grace, locked, authenticated), based on a research pass
that read the Identity module's operational user login flow. That assumption was **wrong for coaches**
— traced twice, independently, against the real backend source
(`CustomerAccountAuthController` → `CustomerAccountLoginCommandHandler`/`VerifyCustomerAccount2FACommandHandler` →
`TokenResponse`): `mustChangePassword`, `subscriptionStatus`, `requiresWorkspaceSelection`
exist on the shared response DTO but are set **only** by operational-user handlers — zero
coach-side assignment sites anywhere in the backend. `isLocked`/`isDisabled` don't exist as
response fields at all. A coach has exactly one tenant, always.

Real coach auth surface:
- `POST /auth/customer-account/login` → success (tokens) | `Requires2FA: true` (empty tokens) | 401 with
  `errorCode` ∈ `AUTH_INVALID_CREDENTIALS | AUTH_ACCOUNT_LOCKED | AUTH_ACCOUNT_DEACTIVATED`.
- `POST /auth/customer-account/2fa/verify` → success | 422 with `errorCode` ∈
  `2FA_INVALID_CODE | 2FA_CODE_ALREADY_USED | 2FA_NOT_ENABLED`.
- `AuthBloc` states: `AuthUnknown → Unauthenticated({error}) → Authenticating → Requires2FA →
  Authenticated`. A failed login/2FA attempt does **not** produce a new state — it carries a
  typed error on the state it was attempted from. No workspace-selection or
  change-password screens/routes exist (there is no backend endpoint for a coach to reach).
- **The refresh token rotates and revokes with zero grace on use.** Two concurrent refresh
  calls → the second gets `SESSION_REVOKED` → spurious logout. `RefreshInterceptor`
  (`lib/core/network/refresh_interceptor.dart`) implements two guards against this — a
  single-flight future stored before any `await`, and a staleness check comparing the token
  a failed request used against the current vault token. Read its doc comment fully before
  changing anything in this file; this was the most heavily-scrutinized code in the whole
  skeleton (two rounds of independent review tracing dio, bloc, and bloc_concurrency internals).

Full detail, citations, and the correction's own record: architecture spec §7.2 and §22
(Deviations record).

---

## 6. Security — P0 stop conditions

**Fix or safely contain before any dependent work.** These are hard stops, not suggestions:

- Cross-tenant data exposure
- Auth bypass / permission bypass
- Raw secret storage or secret logging (includes: encryption keys reaching exception
  messages that flow into logs or crash reporters — this exact bug was found and fixed once
  already in this codebase; the fix pattern is in `lib/core/db/database_opener.dart`)
- **Revoked-device syncing** — a device whose session is revoked must never push queued
  offline mutations. `OutboxWorker` (`lib/core/sync/outbox_worker.dart`) checks session
  validity before every push batch and hard-stops on failure; this check was independently
  verified statement-by-statement — do not add a second push path that bypasses it.
- Unauthorized youth-data exposure (this app handles minors' evaluation/development data —
  treat every data-exposure question with that weight)
- Migration/data loss

**Target security posture:** OWASP **MASVS/MASTG** (Mobile Application Security Verification
Standard / Testing Guide) **MAS-L2** test profile before pilot (not "L1" — MASVS v2 removed
control-level L1/L2 labels; MASVS-AUTH's tests are entirely L2-tier, and this app's data
justifies that bar). **This is deliberately not OWASP ASVS** — ASVS is OWASP's *web/API*
application standard; it's the right bar for `SCRIPE-Backend`'s HTTP surface, not for a mobile
client binary. If a task or a requirement says "ASVS" in the context of this repo specifically,
that's very likely meant as MASVS — check before treating it as a literal ASVS control, since
several ASVS categories (server-side session management, HTTP security headers) don't apply to
a mobile client at all. Full MASVS compliance matrix: architecture spec §17.

**Offline containment:** server-side revocation cannot reach an offline device. The offline
lease (`lib/core/sync/offline_lease.dart`) is the actual security boundary for that case —
default 7-day horizon, refused reads + crypto-shred on expiry. Do not treat this as
optional plumbing.

**Crypto-shredding, not deletion:** `PurgeService` (`lib/core/db/purge_service.dart`)
destroys the encryption key first — that's what makes data unrecoverable, per NIST SP 800-88.
File deletion is best-effort cleanup on top, not the security boundary itself.

---

## 7. Offline sync protocol

Binding envelope shape and server-side processing rules: Football Intelligence blueprint
§23, preserved in `docs/architecture/football-intelligence-blueprint-excerpt.md`. Every
mutation carries an `operationId` (server dedupes on it — client-side retry is safe by
design), `clientSequence` (FIFO ordering), and `baseVersion` (optimistic concurrency). Nine
named conflict classes exist server-side (duplicate submission, independent metric values,
same-metric correction, segment overlap, stale trial transition, archived template version,
removed-from-roster, session-closed grace period, permission-revoked) — do not invent a
tenth without checking whether it's actually one of these first.

---

## 8. Testing

`bloc_test` + `mocktail`. Every test must verify real behavior, not mock interactions in
isolation — this codebase's review process repeatedly caught and rejected tests that looked
correct but could pass even with the underlying bug still present (see the git history around
`refresh_interceptor_test.dart` for the canonical example: a test that used the real dio
pipeline passed even with a broken single-flight guard, because `QueuedInterceptor`'s error
queue accidentally masked it — a second test bypassing the queue was needed to actually prove
the property). When testing a concurrency-sensitive or security-sensitive property, ask
whether your test could pass for the wrong reason before trusting it.

Local gate: `flutter analyze --fatal-infos` + `flutter test` + `dart format --output=none
--set-exit-if-changed .`. `flutter build apk` is CI's job — see §10.

---

## 9. Commit & code security rules

**Hard rules. No exceptions.**

### Commits
- Never reference Claude, Anthropic, or any AI tool in commit messages
- Never use `Co-Authored-By` footer with AI tool names
- No vendor lock-in language
- Commits are team work only

### Codebase
- Zero Claude/Anthropic references anywhere in the app
- No comments crediting an AI tool
- No docs mentioning AI-tool build
- The app is team property, stands alone

### Security
- Never commit API keys, secrets, tokens
- No hardcoded credentials
- No environment secrets in code — `--dart-define-from-file` values are non-secret by design
  (base URL + flags only); real secrets never belong in this app at all
- Assume code could be public or audited
- Never print secrets in logs, error messages, or debug output

P0 violation if ignored. Fix before merge.

---

## 10. Known issues

`docs/architecture/known-issues.md` — currently: `flutter build apk` fails on the Windows
machine this skeleton was built on, due to a diagnosed JVM/Gradle AF_UNIX socket defect,
unrelated to app code, not confirmed to affect other machines. **CI
(`.github/workflows/ci.yml`, GitHub Actions Linux runners) is the authoritative Android
build gate** — it is unaffected by this bug. If you hit a *different* CI failure, it's real;
fix it (see the git history around `compileSdk` bumps for a recent example of a genuine
plugin-driven Android SDK requirement change).

---

## 11. Standalone-clone caveats

This repo is self-contained for **building, testing, and understanding the skeleton**. Two
things genuinely still assume broader access, and you should say so honestly rather than
guess if you hit them:

- **Live backend contract verification.** The DTOs/routes documented in §5 and implemented
  in `lib/features/auth/data/` were verified against the real `SCRIPE-Backend` source at a
  point in time. If that backend changes, this repo alone won't tell you — you'd need
  access to `SCRIPE-Backend` (or updated API documentation from whoever owns it) to
  re-verify. Don't assume the documented contract is still exactly current without a way to
  check.
- **The Football Intelligence blueprint's full text.** `docs/architecture/football-intelligence-blueprint-excerpt.md`
  preserves the directly-governing architecture sections (§22, §23) for standalone use. The
  full blueprint (product scope, business rules, the other ~40 use-case specifications) lives
  in the `SCRIPE-Vertical` sibling repo / SCRIPE monorepo and is not duplicated here — most
  of it governs backend/web scope outside this Flutter app anyway, and §4's design-handoff
  folder already reconciles itself against it in detail.

Everything else — architecture, decisions, corrections, security rules, the design system,
the product spec — is physically in this repo.
