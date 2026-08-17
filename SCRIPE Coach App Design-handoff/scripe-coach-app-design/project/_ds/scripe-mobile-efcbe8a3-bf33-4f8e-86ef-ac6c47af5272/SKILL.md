---
name: scripe-coach-design
description: Use this skill to generate well-branded interfaces and assets for the SCRIPE Coach App (sports operations OS — coach field-side mobile/tablet app), either for production or throwaway prototypes/mocks. Contains essential design guidelines, colors, bilingual EN/AR typography, light/dark tokens, logo asset, and UI kit components for prototyping.
user-invocable: true
---

Read the README.md file within this skill, and explore the other available files.

Key rules while designing for SCRIPE Coach App:
- Link `styles.css` for all tokens/classes; load lucide UMD + `_ds_bundle.js` for React components (`window.SCRIPEMobile_efcbe8`).
- Neutral-first surfaces (Stone light / Ink+Charcoal dark); **Signal Lime `#C6FF00` with Ink text** only for primary action, selection, focus, progress, active nav and review-ready — never a wash, never white-on-lime, never "success". Pitch colour only inside pitch/spatial contexts. Status = colour + icon/shape + label (offline Ink · queued dashed slate · syncing cyan · conflict rose · rejected hatched · read-only dotted).
- Light and dark via `data-theme`; Arabic via `dir="rtl" lang="ar"` — both are first-class, test both.
- Engineered geometry: radii 2/4/6/8/12, hairline borders, 3px accent rails, mono overlines for panel headers. Every measurement (time, counts, duration, completeness, queue depth) is IBM Plex Mono tabular.
- Touch targets ≥44px (48 preferred); calm operational copy ("Saved on this device · Pending sync"); fit/evidence language preserves uncertainty; no emoji.
- `assets/logo.png` is the **official mark** — use it unmodified wherever the logo slot appears; never redraw it or derive colour/form from it.

If creating visual artifacts (slides, mocks, throwaway prototypes, etc), copy assets out and create static HTML files for the user to view. If working on production code, you can copy assets and read the rules here to become an expert in designing with this brand.
If the user invokes this skill without any other guidance, ask them what they want to build or design, ask some questions, and act as an expert designer who outputs HTML artifacts _or_ production code, depending on the need.
