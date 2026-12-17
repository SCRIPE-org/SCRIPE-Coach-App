# Contributing to SCRIPE-Coach-App

> **Proprietary Closed-Source Repository:** `SCRIPE-Coach-App` is commercial, confidential software governed by [LICENSE](./LICENSE). Contributions are restricted to authorized SCRIPE engineers and contractors.

---

## 1. Prerequisites & Setup

- **Flutter SDK:** stable channel (`Dart ^3.13.0` in `pubspec.yaml`)
- **Android SDK** (for local Android testing/builds)

```bash
flutter pub get
cp env/example.json env/dev.json
dart run build_runner build --delete-conflicting-outputs
flutter gen-l10n
```

*(Never commit `env/dev.json`, `env/stg.json`, `env/prod.json`, release keystores, or signing properties.)*

---

## 2. Branching & Micro-Commits

1. Branch cleanly from `origin/development` using `<type>/<ISSUE-KEY>-<domain-slug>` (`feat/`, `fix/`, `security/`, `refactor/`, `perf/`, `docs/`, `chore/`).
2. Never commit directly to `main` or `development`.
3. Commit each small compiling + tested slice immediately using Conventional Commits (`feat(auth): ...`, `fix(offline): ...`, `test(l10n): ...`).

---

## 3. Architecture, Flavors & RTL Discipline

- Follow `AGENTS.md` and `docs/architecture/2026-08-16-coach-app-architecture-design.md` (Clean Architecture + BLoC, Drift offline core, `flutter_secure_storage`, zero embedded secrets).
- Test with explicit flavors:
  - `flutter run --flavor dev --dart-define-from-file=env/dev.json`
- Complete the **RTL review checklist** in [README.md](./README.md#rtl-review-checklist) for every UI change (`en` + `ar` with Western Arabic numerals `0–9` and non-mirrored `AppSwitch` toggles).

---

## 4. Verification Gates

Run locally before every commit/PR:

```bash
dart format --output=none --set-exit-if-changed .
flutter analyze --fatal-infos
flutter test
```

From the parent monorepo root, also run:

```bash
scripe arch-check --target mobile
```

> **Android APK Build Gate:** If local Windows JVM tooling hits the documented `WEPollSelectorImpl` / `AF_UNIX` defect (`docs/architecture/known-issues.md`), `flutter analyze --fatal-infos` + `flutter test` serve as the authoritative local gate while Linux GitHub Actions (`.github/workflows/ci.yml`) runs `flutter build apk --debug --flavor dev --dart-define-from-file=env/dev.json`.

---

## 5. Security, Code of Conduct & IP Assignment

- Report security vulnerabilities privately via [SECURITY.md](./SECURITY.md).
- Follow [CODE_OF_CONDUCT.md](./CODE_OF_CONDUCT.md).
- All contributions are exclusively owned by and assigned to SCRIPE under [LICENSE](./LICENSE).
