# SCRIPE Coach App Design System

SCRIPE is a modular, multi-tenant **Sports Operations OS** (Venue · Academy · Football Intelligence · Club). This design system governs the **Coach App** — the field-side mobile/tablet workspace coaches use before, during, and after sessions: Today priorities, sessions, rosters, fast attendance, observations, quick & detailed evaluations, the tactical/formation workspace, Position Trials with explainable Position Fit, development plans, and offline-first sync with conflict recovery.

Two product layers, strictly separated: a **sport-neutral Coach Core** (sessions, groups, athletes, attendance, observations, sync) and the **optional SCRIPE Football Intelligence pack** (positions, formations, pitch, trials, fit). Football concepts never leak into core surfaces. English LTR and Arabic RTL are equal first-class experiences; light and dark are independently designed themes sharing one semantic token architecture.

**Identity status:** the system was migrated to SCRIPE's approved visual territory — **Signal Lime / Ink / Charcoal / Mineral / Stone**. The previous violet-led direction is superseded and no longer valid anywhere in this project. The **logo is final**: `assets/logo.png` is the official mark. Do not redraw it, recolor it, or derive any part of the visual system from it.

## Authority order
1. The written design-system direction (project brief)
2. Brand principles in this readme + the `guidelines/` cards
3. `assets/logo.png` — the official mark; never redraw it
4. Reference boards (atmosphere/density only)

## PERSONALITY
50% **command centre** · 35% **performance instrumentation** · 15% **premium sports institution**. Traits: precision, control, motion, performance, clarity, confidence, reliability. It should read as professional field equipment. It must never read as an AI assistant, gaming HUD, cyberpunk interface, betting product, fitness tracker, generic Material dashboard, or an iOS productivity template.

## CONTENT FUNDAMENTALS
- **Voice:** calm, operational, action-first. Verbs lead: "Take attendance", "Save draft", "Submit evaluation", "Review conflict". Sentence case everywhere; no exclamation marks, no hype, no emoji in product UI.
- **State is explicit:** "Saved on this device", "Queued — waiting to send", "Retry is safe — nothing was duplicated". Never "Something went wrong" — say what failed, what was saved, what to do next.
- **Evidence language preserves uncertainty:** "High fit based on current evidence", "Evidence completeness: 65%", "More evidence is needed in defensive transition", "Coach review required". Forbidden: "perfect fit", "AI-selected position", "guaranteed potential". Missing is not zero; N/A is not failure; the authorized human decides.
- **Person:** the app addresses the coach as "you"; the coach is named in audit lines ("Confirmed by Omar Hassan · 17:42").
- **Numbers:** mono tabular figures; times as 17:00–18:30; counts as 16/18. Western digits in both EN and AR (product policy default).
- **Arabic** is written natively, not translated mechanically: no uppercase, no letter-spacing, taller line-height, mono overlines fall back to Plex Arabic. Sample content: Nile United Football Academy / أكاديمية النيل يونايتد, coach Omar Hassan, group U-15 Elite (all illustrative).

## VISUAL FOUNDATIONS
- **Color:** neutral-first shells with one controlled signal. **Signal Lime `--lime-500 #C6FF00`** marks primary action, selection, focus, progress, active navigation and review-readiness — always with **Ink text, never white**, never as a background wash, never as body text, and never as "success". Light: warm **Stone** canvas `#EFEDE8`, white panels, hairline borders, mineral text. Dark: **Ink** canvas `#0B0D12` with **Charcoal** steps (`#12141A → #1A1D22 → #23262D`) — elevation is a lighter surface plus a hairline, never glow, never pure black. Semantic states are independent systems: green success/present · blue info/excused · amber warning/late · red danger/absent · mineral neutral/unmarked. Work states have their own family: **offline** (Ink, calm, never red) · **syncing** (cyan) · **queued** (slate, dashed) · **conflict** (rose) · **rejected** (deep red + hatch) · **needs review** (the one lime state) · **read-only** (mineral, dotted). Status is always colour **+ icon/shape + label** — it must survive greyscale and sunlight. **Pitch colour lives only inside spatial contexts** (`--pitch-surface`, tint variant for summaries) — never the app shell.
- **Type:** **IBM Plex Sans** (EN UI) · **IBM Plex Sans Arabic** (AR) · **IBM Plex Mono** (every measurement, overline and code) · **Archivo at 125% width** for identity moments only (launch, academy context, hero empty states). Scale: display 32/26 · titles 23/19/17 · body 16/15/13 · label 14/13 · caption 12 · overline 11 mono caps · metrics 34/26/19 mono tabular. Nothing below 12px. Time, counts, duration, completion, evidence and queue depth always get the mono treatment.
- **Spacing:** 4px scale (`--sp-*`); gutters 16/20/24 by width class; card padding 16; section gap 24. Touch: 48px preferred, 44 minimum, 56 field-critical.
- **Geometry:** engineered, not soft. Radius 2 xs · 4 inputs/chips · 6 buttons/controls · 8 panels · 12 sheets/dialogs · full only for physically round things (switch, avatar, player marker). Borders 1px hairline, 1.5 strong, 2 selected, **3px accent rail** (`--rule-w`) for selected/flagged/tone edges. Panel headers are mono overlines on a tinted strip. Structured lists with hairline dividers; no pill panels, no pastel cards, no rounded-everything.
- **Backgrounds:** flat surfaces only; no gradients, washes or textures. Photography/imagery only inside contextual media slots.
- **Elevation:** light = border + `--shadow-1/2`; overlays `--shadow-3`/sheet. Dark = surface steps + hairline. Shadow is reserved for what genuinely floats (sheets, dialogs, toasts, dragged markers).
- **Motion:** 80 instant · 140 fast · 200 standard · 260 deliberate (sheets/dialogs) · 340 spatial (player placement — the only settle). `--ease-standard` default. Motion is directional and reports state; it never decorates. Reduced motion keeps every state change and drops the travel.
- **Interaction states:** hover = ghost tint; press = darker step + 1px downward shift; selected = lime rail + tint + weight (never tint alone); focus = 2px Ink ring + lime halo on light, 2px lime ring on dark; disabled = 45% neutral. Whole rows/markers are touch targets.
- **Panels:** surface-1, 1px border, 8px radius, no shadow, 16px padding. Lists = bordered ListGroup with hairline dividers.
- **Direction:** logical properties throughout; chevrons/back/progress/rails mirror in RTL; logo, pitch attack direction, charts, and digits never mirror.

## ICONOGRAPHY
- **Lucide** (outline, 2px stroke, round caps) via pinned CDN UMD: `https://unpkg.com/lucide@0.469.0/dist/umd/lucide.min.js`, wrapped by the `Icon` component (`components/core/Icon.jsx`) — the only icon path. No emoji, no hand-drawn SVGs, no mixed sets. Sizes 16/20/24/28. Functional mineral gray (`--text-secondary/tertiary`); lime only when active/selected; status hues for status. Icon-only actions always carry `label`.
- Recurring glyphs: home, calendar-days, users, layout-grid (nav) · clipboard-check (attendance) · pencil-line (observation) · list-checks (evaluation) · target (trial) · refresh-cw / wifi-off / clock / git-branch / ban / eye / lock (sync, offline, queued, conflict, rejected, review, read-only) · shield (group, excused).
- The pitch's field markings are drawn geometry inside `Pitch.jsx` (spatial diagram, not iconography).

## Using the system
```html
<link rel="stylesheet" href="styles.css">            <!-- tokens + base + component classes -->
<script src="https://unpkg.com/lucide@0.469.0/dist/umd/lucide.min.js"></script>
<script src="_ds_bundle.js"></script>                 <!-- then: const { Button } = window.SCRIPEMobile_efcbe8 -->
```
Theme: `data-theme="dark"` on any scope (default light). Direction: `dir="rtl" lang="ar"` — components mirror automatically. Tokens live in `tokens/*.css` in three tiers — primitives (`--lime-500`, `--ink-950`, `--stone-200`) → semantic (`--surface-1`, `--action-primary-bg`, `--queued-text`) → component (`--nav-bg`, `--input-border`, `--fab-bg`). Consume semantic or component names, not primitives.

## Components
Actions: **Button** (primary lime / secondary / command / tonal / ghost / danger), **IconButton** · Core: **Icon**
Inputs: **TextInput**, **Select**, **Checkbox**, **Radio**, **Switch**, **SegmentedControl**, **Chip**, **RatingScale**
Navigation: **AppBar** (incl. command variant), **BottomNav** (4 tabs + Quick Add), **NavRail** (compact/expanded), **Tabs**
Containers: **Card** (panel, inset, command, flagged), **ListRow**, **ListGroup**, **BottomSheet**, **Dialog**
Feedback: **Badge**, **StatusDot**, **Banner**, **Toast**, **ProgressBar**, **ProgressRing**, **Skeleton**, **EmptyState** — all carrying the 13-tone status vocabulary
Session: **SessionCard**, **AttendanceControl** (present/late/absent + optional excused), **AttentionItem** · Athlete: **AthleteRow**, **Avatar**, **JerseyNumber**
Entry: **RestorationStepper**, **AcademyCard**
Pitch (FI): **Pitch**, **PlayerMarker** · Intelligence (FI): **TrialStatus**, **FitSummary**, **EvidenceMeter**, **EvaluationMetricRow**, **DevelopmentGoal**
Sync: **SyncStatusPill**, **SyncQueueItem**, **ConflictCard**
Each component: `<Name>.jsx` + `<Name>.d.ts` (props) + `<Name>.prompt.md` (usage) in `components/<group>/`.

## UI kits
`ui_kits/coach_app/` — one interactive shell (`index.html`) proving the system across **Today, Session, Attendance, Quick Evaluation, Tactical Board, Athlete/Development, Sync Center**, with live toggles for light/dark, English/العربية (full RTL), phone/tablet (bottom nav ↔ expanded rail, recomposed layouts). **Phase 1** (`phase1.html`): the entry flow — Launch → Restoration → Sign in → Forgot password → Academy context, always branded dark — into the authenticated shell with profile menu and academy switcher; scenario switches for valid/expired/no-session/network-failure restores, invalid credentials, 1 vs 2 academies.

## Index
- `styles.css` — global entry (imports everything below)
- `tokens/` — `fonts.css`, `colors.css`, `typography.css`, `spacing.css`, `elevation.css`, `motion.css`, `layout.css`, `base.css`
- `components/components.css` — component classes (`.scr-*`)
- `components/<group>/` — React primitives + per-group `@dsCard` specimen
- `guidelines/` — Brand (direction, one system/two themes, logo slot, voice, do/don't) · Colors (Signal Lime, Stone light, Ink dark, semantic states, work states, progress & measurement, pitch) · Type (roles, numbers, Arabic) · Foundations (spacing, radius & rails, elevation, motion, touch, focus & selection, iconography, RTL, accessibility) · Patterns (offline & sync ladder, attendance, session workspace, navigation, position trial & evidence, tablet)
- `ui_kits/coach_app/` — interactive Coach App recreation
- `assets/logo.png` — the official mark
- `thumbnail.html`, `SKILL.md`

## Open decisions (not invented here)
- **[PRODUCT DECISION REQUIRED]** Authentication contract (email/password assumed representative; MFA/SSO/passkeys unconfirmed) · attendance policy default (unmarked vs present-by-exception) and whether excused/injured marks are permitted per academy · notification/search scope · theme source (system vs user preference) · digit style policy for Arabic (Western assumed).
- **[DESIGN DECISION REQUIRED]** Detailed Evaluation category navigation; notification centre scope.
- **[BRAND, EXTERNAL]** Official font binaries.
- **Decided in Phase 1:** entry surfaces (Launch → Academy Context) are always branded dark with an intentional transition into the workspace theme; last-used academy restores automatically (switcher lives in the shell).

## Caveats
- **Fonts are Google-Fonts stand-ins** (IBM Plex Sans / Sans Arabic / Mono, Archivo for expanded display) — no brand fonts were provided. Swap `tokens/fonts.css` to `@font-face` when official binaries arrive; keep the four roles (UI, Arabic, mono measurement, expanded display).
- Icons load from the pinned lucide CDN; offline consumers should vendor the file.
- The logo asset (`assets/logo.png`) is the final mark, transparent-background, safe for both light and dark placements.
