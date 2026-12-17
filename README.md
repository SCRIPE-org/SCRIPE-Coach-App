# SCRIPE Coach App

[![License: Proprietary](https://img.shields.io/badge/License-Proprietary-111827.svg)](./LICENSE)

Flutter client for SCRIPE coaches — part of the SCRIPE Sports Operations OS product family
(`SCRIPE Football Intelligence`, see the master blueprint stack in the root `SCRIPE` repo).

This repository currently holds the **application skeleton**: full core foundation
(network, auth/session, offline core, device security hooks, DI, routing, theming
tokens, l10n, error handling, observability, general widget library) plus
functional-but-unstyled screens (Splash, Login/2FA, Home shell, Settings). Every
screen carries a `// REDESIGN-PENDING` marker — the visual design system lands later
as a token/widget swap, not a rewrite. See the architecture doc and plan linked below
for exactly what is and isn't in scope.

## Prerequisites

- Flutter SDK, stable channel (`environment.sdk: ^3.13.0` in `pubspec.yaml`). CI
  resolves `stable` fresh on every run rather than pinning a version — match that
  locally with a reasonably current stable Flutter install.
- Android SDK (for Android builds/emulators). No Xcode/macOS is available on the
  primary dev machine this skeleton was built on — see **iOS** below.

## Setup

```bash
flutter pub get
cp env/example.json env/dev.json
```

`env/*.json` files are gitignored except `env/example.json` (they can carry real
backend URLs); `env/dev.json` is the one the `dev` flavor's run/build commands below
read via `--dart-define-from-file`. Create `env/stg.json` and `env/prod.json` the same
way (copy `example.json`, then edit `API_BASE_URL`/`FLAVOR`) when you need those
flavors — none of the `--dart-define` values are secret; the app ships zero secrets by
design (base URL + non-secret config only).

Run codegen once after `pub get` (regenerate any time you change `@JsonSerializable`
models, Drift tables, or `.arb` files):

```bash
dart run build_runner build --delete-conflicting-outputs
```

l10n (`AppLocalizations`) regenerates automatically as part of `flutter pub get` /
`flutter run` / `flutter build` (`generate: true` in `pubspec.yaml`, driven by
`l10n.yaml` against `lib/core/l10n/arb/*.arb`). To force a regen without a full build:

```bash
flutter gen-l10n
```

## Flavors

Three flavors — `dev` / `stg` / `prod` — as native Android product flavors
(`android/app/build.gradle.kts`), selected with `--flavor` and read in Dart via
`appFlavor`. Per-flavor config comes from `--dart-define-from-file=env/<flavor>.json`.

```bash
# dev
flutter run --flavor dev --dart-define-from-file=env/dev.json

# stg (after creating env/stg.json — see Setup)
flutter run --flavor stg --dart-define-from-file=env/stg.json

# prod (after creating env/prod.json — see Setup)
flutter run --flavor prod --dart-define-from-file=env/prod.json
```

Debug APK build (same pattern the CI workflow uses for `dev`):

```bash
flutter build apk --debug --flavor dev --dart-define-from-file=env/dev.json
```

### iOS

`flutter create` targeted Android + iOS. The iOS project exists (`ios/Runner.xcodeproj`)
and native code (`AppDelegate.swift`, screen-privacy method channel) is written against
real SDK source, but there is only the single default `Runner` scheme — per-flavor Xcode
schemes are not wired up yet, and the iOS target has never actually been compiled on this
codebase (no Xcode/macOS available where the skeleton was built; CI only builds the
Android debug APK). Treat any iOS build as unverified until an Xcode-capable machine or
CI job exercises it. See `docs/architecture/2026-08-16-coach-app-architecture-design.md`
§21 ("No iOS build gate exists anywhere in this plan").

## Testing

```bash
flutter analyze --fatal-infos
flutter test
```

This is the project's local verification gate (see **Local build-gate note** below for
why `flutter build apk` isn't part of it on every machine). Both commands must be clean
before a change is considered done.

## Local build-gate note

`flutter build apk` is currently **blocked on the dev machine this skeleton was built
on** by a diagnosed, machine-level Windows defect (`WEPollSelectorImpl` /
`UnixDomainSockets.connect0` "Invalid argument" — an AF_UNIX loopback-socket issue in
the JVM/Gradle toolchain, reproduced across three independent JDKs and four remediation
attempts). It is **not** an app-code or Gradle-config defect. Full diagnosis:
`docs/architecture/known-issues.md`.

Standing policy while that's unresolved on this machine: `flutter analyze` +
`flutter test` are the authoritative **local** gate. `flutter build apk` is deferred to
**CI** (`.github/workflows/ci.yml`), which runs on Linux GitHub-hosted runners and is
unaffected by this bug — CI is the authoritative Android build gate until the local
defect is resolved. If your machine doesn't hit this issue, running
`flutter build apk --debug --flavor dev --dart-define-from-file=env/dev.json` (and the
same for `stg`, after creating `env/stg.json`) locally is a welcome extra check, just
not a required one.

## Architecture & planning references

- **Start here for repo governance / agent context:** `AGENTS.md` (standalone — no sibling
  SCRIPE repo access required) and `CLAUDE.md` (Claude-specific adapter). Covers
  architecture, security rules, the auth-model correction, and — critically — points to
  `SCRIPE Coach App Design-handoff/` for the already-approved 2D product/UX spec and the
  real SCRIPE-Mobile design system, which supersede this skeleton's provisional theme tokens.
- Architecture design spec: `docs/architecture/2026-08-16-coach-app-architecture-design.md`
  (ratified decisions, layering, auth/sync protocol, edge-case matrix — §20 of that doc
  is mapped test-by-test in `docs/architecture/edge-case-verification.md`; §21 tracks
  open items, §22 records deviations from the original design as they were discovered).
- Implementation plan: `docs/plans/2026-08-16-skeleton-implementation-plan.md` (each task's
  "corrected 2026-08-17" notes capture where reality diverged from the initial plan and why).
- Known issues: `docs/architecture/known-issues.md` (the local build-gate defect, in full).
- Per-task execution record (briefs, per-task review findings, fix-round history) lived in
  the gitignored `.superpowers/sdd/` workspace during implementation and was removed once
  the final whole-branch review closed — the git commit history is the durable record;
  every task's diff, review outcome, and fix-round is a real commit on this branch.

## RTL review checklist

Arabic (`ar`) is a first-class locale, RTL, with Western Arabic numerals (0–9) used
app-wide in both locales by design (see spec D10). CI's golden tests render Ahem glyphs,
which verify layout geometry only — **never actual Arabic shaping** — so manual RTL
review is mandatory for any screen or widget change. Before merging UI changes, check:

- [ ] Switch the running app to Arabic (Settings → language) and revisit every screen
      touched by the change.
- [ ] Text, icons, and layout mirror correctly LTR ↔ RTL (padding/alignment/icon
      direction flip; nothing stays pinned to a hardcoded left/right edge that should be
      "start"/"end" instead).
- [ ] **Switches/toggles are the standing exception: they stay LTR-pinned, never
      mirrored, never wrapped in a direction-forcing container** — verify any new
      `AppSwitch` usage did not accidentally get wrapped in something that flips it.
- [ ] Directional imagery (arrows, pitch/tactics graphics, etc.) is mirrored
      deliberately via a checklist, not automatically — confirm any new image asset was
      actually reviewed, not just left as-is.
- [ ] Arabic text renders without truncation/overflow in the widths this app actually
      uses (Arabic strings often run longer than their English source).
- [ ] Numerals stay Western Arabic (0–9) in both `en` and `ar` — never Arabic-Indic
      digits (see spec D10 for why `intl`'s digit handling is deliberately not relied on
      here).
- [ ] Full re-layout on runtime locale switch: no stale LTR-only positioning left over
      from before the switch (see
      `test/app/scripe_coach_app_test.dart` for the automated version of this check).

---

## Governance & Licensing

**Proprietary & Confidential** — Copyright (c) 2025-2026 SCRIPE. All rights reserved.  
This repository is closed-source commercial software; see [LICENSE](./LICENSE) for full terms.

- [Security Policy](./SECURITY.md)
- [Contributing Guide](./CONTRIBUTING.md)
- [Engineering Code of Conduct](./CODE_OF_CONDUCT.md)
