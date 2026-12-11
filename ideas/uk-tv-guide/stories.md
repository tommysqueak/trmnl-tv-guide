# UK TV Guide for TRMNL — Stories

Build in order; story 1 kills the only approach-threatening risk.

| # | Story | Acceptance |
|---|-------|------------|
| 1 | Self-fetching transform: `polling_url` empty; `transform.py` streams the Freeview EPG, emits lean Now/Next JSON for hardcoded channels (BBC One London HD, ITV1 HD, Channel 4 London, 5 HD); AGENTS.md data-flow note updated | `trmnlp test` green with an EPG fixture mock; transform time/memory within TRMNL's limits |
| 2 | Now/Next board on `full.liquid`: 4 channels, Now + 2 Next each, TRMNL design-system classes, non-scrollable | Screenshot in `report/` reads correctly at device size |
| 3 | Local-time correctness: every time in the viewer's timezone (device tz), Now/Next boundary computed at refresh, overnight-gap handling | Midnight-straddling fixture renders correct Now/Next |
| 4 | Refresh cadence: `refresh_interval` 1440 → 15–30 min | Now/Next never stale past one programme slot |
| 5 | Channel choice: settings select field backed by EPG repo `channels.json`, exactly 4 channels | Changing the setting changes rendered channels |
| 6 | Favourites: text field(s) for followed programmes; next airings (title, channel, local time) within the 7-day EPG | No airing within 7 days renders a clear empty state |
| 7 | Remaining views: half_horizontal, half_vertical, quadrant (2 channels, tighter rows) | Publishable-recipe test passes at all sizes |
| 8 | Rename & publish: "My Plugin" → "UK TV Guide" chain, description, README, dark_mode, `trmnlp push` | Live on device; recipe-store listing |

## Constraints (spike, 2026-12-10)

- Source: dp247/Freeview-EPG `epg.xml` — XMLTV, 287 channels, 48,322 programmes, 21.7 MB, UTC times, 7-day lookahead, served as `text/plain`.
- Hosted transform VM: 128 MB / 5 s; merge variables over 100 kB fail the render.
- Measured: polling the raw EPG feeds the transform a 21 MB string — `json.loads` alone peaks 99 MB, with parsing 129–192 MB. Infeasible.
- Self-fetch + incremental parse: ~24 MB, 0.17 s parse. Download fits the 5 s window.
- Decision: `polling_url` stays empty; the transform fetches the EPG itself — overrides this repo's declarative-HTTP rule, which is infeasible at this payload size. `trmnlp test` mocks a transform's own HTTPS requests.
- EPG repo `channels.json` (89 kB) backs story 5's channel select field.
