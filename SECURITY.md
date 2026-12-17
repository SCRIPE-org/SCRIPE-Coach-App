# Security Policy (`SCRIPE-Coach-App`)

> **Proprietary Closed-Source Software:** `SCRIPE-Coach-App` is commercial, confidential software governed by [LICENSE](./LICENSE). Do **not** open public GitHub issues, pull requests, or discussions for security vulnerabilities.

## 1. Supported Versions

| Version / Branch | Supported | Status |
|---|---|---|
| `development` (Flutter stable / Dart `^3.13.0`) | Yes | Active security maintenance |
| Older unmaintained branches | No | Not supported |

---

## 2. Reporting a Vulnerability

Please report all mobile application security issues privately:

1. **GitHub Private Security Advisory (Preferred):** <https://github.com/SCRIPE-org/SCRIPE-Coach-App/security/advisories/new>
2. **Security Team Email:** `security@scripe.org` (Subject: `[SECURITY] SCRIPE-Coach-App — <Summary>`)

Include affected screen/BLoC/native platform channel, device OS version, reproduction steps, and impact assessment.

### Response Timeline (CVSS-Driven)

| Milestone | SLA |
|---|---|
| Initial acknowledgment | Within **24 hours** |
| Triage & reproducibility assessment | Within **72 hours** |
| Critical (`CVSS >= 9.0`) patch target | Within **7 business days** |
| High (`CVSS 7.0–8.9`) patch target | Within **14 business days** |

---

## 3. Mobile Security Controls

- **Zero Embedded Secrets:** `env/*.json` and `--dart-define-from-file` configurations carry only non-secret API base URLs and flavor identifiers (`dev`, `stg`, `prod`). Never embed API secrets, signing keys, or service credentials in the mobile binary.
- **Session & Offline Purge Discipline:** Authentication tokens reside in platform secure storage (`flutter_secure_storage`), and logout/session revocation purges local Drift SQLite tables and offline outbox queues cleanly to prevent cross-account data bleed on shared coaching devices.
- **Native Screen Privacy & Device Security:** Native iOS (`AppDelegate.swift`) and Android protections guard sensitive views and enforce device security checks.
- **Production Signing Hygiene:** Release Android keystores, `key.properties`, and iOS provisioning profiles must never be committed to version control.
- **Architecture Gate:** Run `scripe arch-check --target mobile` alongside `flutter analyze --fatal-infos` and `flutter test` before opening PRs.
