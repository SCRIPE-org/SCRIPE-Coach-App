# CLAUDE.md

> **Claude Code Operating Adapter for SCRIPE Coach App**
>
> **Authority:** Subordinate to `AGENTS.md` in this repo. This file is not the product or
> architecture source of truth — it's the Claude-specific "how to work here" layer.
> `AGENTS.md` is standalone and self-contained; read it first, in full.

---

## 1. Start order

1. Read `AGENTS.md` (this repo's root — full governance, architecture, security rules,
   the design system/product spec pointer, standalone-clone notes).
2. Read this file.
3. Read `docs/architecture/2026-08-16-coach-app-architecture-design.md` (binding architecture
   spec — read the whole thing; it has been corrected in place multiple times, so a section
   near the top and a "corrected 2026-08-17" note later in the same document can both be
   true — the correction wins).
4. Read `docs/plans/2026-08-16-skeleton-implementation-plan.md` for exactly what's built.
5. **If the task touches any 2D feature screen or workflow** (attendance, sessions, tactical
   board, evaluations, trials, development plans, sync/conflict UI): stop and read
   `SCRIPE Coach App Design-handoff/scripe-coach-app-design/project/CLAUDE.md` in full before
   writing any code or making any UX decision. It is a 50-entry, already-approved product/UX
   specification for exactly this work. Do not re-derive UX from the backend blueprint
   excerpt alone — see `AGENTS.md` §4.
6. Check `git log --oneline -20` and `git status --short`. Prose status claims (including in
   this file) go stale; commits don't.

---

## 2. Authority rule

This file does not outrank:
- the user's explicit request;
- `AGENTS.md`;
- the architecture spec's ratified decisions and corrections;
- verified code/tests as as-built truth;
- the design-handoff folder's own `CLAUDE.md`, for anything inside its scope (2D product/UX).

If anything in this file goes stale relative to those, follow the higher authority and,
where practical, correct this file rather than silently working around it — this project's
own history (see the architecture spec's §22 Deviations record) treats documented,
evidence-backed corrections as normal, healthy process, not a failure to hide.

---

## 3. How this codebase actually got built — useful context, not just history

The skeleton (Tasks 1–24, see the implementation plan) was built via
`superpowers:subagent-driven-development`: a fresh implementer subagent per task, a fresh
reviewer subagent per task with a real fix-loop (not rubber-stamping), and a final
whole-branch review before merge. Several genuinely important findings only surfaced because
reviewers independently re-verified claims against primary sources (library internals,
backend source, actual running tests) rather than trusting implementer reports — including
the auth-model correction in `AGENTS.md` §5, a security-relevant token-refresh race, and a
device-key-leaking-into-logs bug. **The pattern that worked:** don't accept "I verified this"
— re-derive it. This applies whether you're implementing or reviewing.

If you're picking up further work here with `superpowers:brainstorming` →
`superpowers:writing-plans` → `superpowers:subagent-driven-development`, that's a proven fit
for this codebase's risk profile (concurrency-sensitive auth/sync code, security-relevant
storage, a real backend contract to verify against) — but it's not mandatory; use your
judgment for the size of the actual task.

---

## 4. Planning behavior

For non-trivial work:
1. Read `AGENTS.md` + the architecture spec + the plan (§1 above).
2. If touching 2D scope, read the design-handoff `CLAUDE.md` (§1.5 above) — do not skip this
   because "it's just a design doc," it is binding product/UX authority.
3. Inspect current repo state — don't assume the skeleton's task list is exhaustive; features
   built after the skeleton won't be described there.
4. If the work is genuinely new UX not covered by the design-handoff spec, that's a real gap
   — flag it rather than inventing UI unilaterally; this project's established pattern is
   [PRODUCT DECISION REQUIRED] / [DESIGN DECISION REQUIRED] markers (see the design-handoff
   `CLAUDE.md`'s own "Open decisions" section for the current list) rather than silent
   assumptions.
5. Plan → implement → verify (`flutter analyze --fatal-infos`, `flutter test`,
   `dart format --output=none --set-exit-if-changed .`) → record what changed and why.

---

## 5. P0 stop rule

See `AGENTS.md` §6 for the full list. Do not recommend "continue and fix later" on any P0.
Fix or safely contain before dependent work.

---

## 6. Commit & code security rules

See `AGENTS.md` §9 — verbatim, hard rules, no exceptions. Most important for a Claude
session specifically: **never reference Claude, Anthropic, or any AI tool in a commit
message, code comment, or doc — including this file's own history.** This has been followed
exactly through the skeleton's ~50 commits; keep it that way.

---

## 7. Known environment quirks (this may not apply to your machine)

The skeleton was built on a Windows dev machine with a diagnosed JVM/Gradle AF_UNIX socket
defect blocking local `flutter build apk` (`docs/architecture/known-issues.md` has the full
diagnosis). If you don't hit this, ignore it — verify locally with the real build command.
If you do hit it, don't re-diagnose from scratch; the doc has four ruled-out theories and the
actual root cause. Either way, CI is the authoritative Android build gate — a CI failure is
real and should be fixed, not attributed to the local quirk.

---

## 8. Final instruction

Read `AGENTS.md`. Verify current state from git, not from any frozen status text. Read the
design-handoff spec before touching 2D UX. Re-derive, don't just trust. Keep every commit
and every line of code free of AI-tool references. When you finish a unit of work, make sure
whoever picks this up next — human or agent, with or without SCRIPE monorepo access — has
everything they need already committed in this repo.
