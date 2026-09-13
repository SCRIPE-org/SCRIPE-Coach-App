## 📋 Coach Mobile App Summary

<!-- Briefly describe the mobile changes, blocs, screens, or offline sync updates. -->

Closes #<!-- Issue Number -->

---

## 🏷️ Change Type

- [ ] 🚀 **Feature** (new coach screen, training flow, or attendance tool)
- [ ] 🐛 **Bug Fix** (mobile app defect or state management bug)
- [ ] 📶 **Offline / Sync** (local SQLite database, queue sync, or conflict handling)
- [ ] 📱 **Platform Fix** (Android or iOS specific behavior)

---

## 🛡️ Mobile Architectural Checklist

- [ ] **Formatting & Analysis:** Passed `dart format` and `flutter analyze --fatal-infos`.
- [ ] **Tests:** Unit and widget tests passing (`flutter test`).
- [ ] **Codegen Freshness:** Ran `flutter gen-l10n` and `build_runner` with zero untracked diffs.
- [ ] **Offline Resilient:** Functions gracefully when network connectivity is lost.
- [ ] **Tablet & Phone Responsive:** Screen renders cleanly across varying mobile viewports.

---

## 📱 Verification Proof

```shell
flutter test
flutter build apk --debug --flavor dev --dart-define-from-file=env/dev.json
```
