# Brand asset inventory (source: SCRIPE-Frontend/public/brand/)

Canonical source lives in the `SCRIPE-Frontend` sibling repo — this app does not vendor
copies except where explicitly wired (see Task 24). Do not redraw, re-trace, or
AI-regenerate any of these per `SCRIPE-Frontend/DESIGN.md`'s brand rule.

| Asset | Path (in SCRIPE-Frontend) | Used for |
|---|---|---|
| App icon source | `public/brand/app-logo-1024.png` | Launcher icon (wired, Task 24) |
| Mark, vector | `public/brand/app-logo.svg` | Copied to `assets/branding/source/`, unwired — available for splash/in-app mark when screens are redesigned |
| Favicon set | `public/brand/favicon.svg`, `favicon-16x16.png`, `favicon-32x32.png`, `favicon.ico` | Web only — not applicable to this app (Android+iOS only, spec D3) |
| Cinematic auth stage asset | `public/brand/auth/login-relay-grid-3d-EXACT-LOOK.svg`, `login-relay-grid-3d.png` | Reference for the eventual redesigned login screen's "canonical 3D mark" auth-stage treatment (`DESIGN.md` §1.1, approved use class 3) — not used by the current placeholder login screen (Task 21), which stays `// REDESIGN-PENDING` |

When the external design system import lands (spec §21 open items), re-check this table —
more assets may exist in `SCRIPE-Frontend` by then that aren't listed here yet.
