# Repository Guidelines

## Project Overview

TRMNL e-ink device plugin: "UK TV Guide for Trmnl". The plugin is a manifest (`src/settings.yml`), Liquid views, and a serverless transform (`src/transform.py`), orchestrated by the `trmnlp` CLI (`trmnl_preview` gem / `trmnl/trmnlp` Docker image). `polling_url` is empty — the transform fetches its data itself; views are placeholders.

## Architecture & Data Flow

Framework-driven pipeline; the repo owns config and templates, the tool does the work:

```mermaid
flowchart LR
    A["src/transform.py<br>(run(input))"] --> B["streams dp247/Freeview-EPG<br>21.7 MB XMLTV"]
    B --> C["lean Now/Next JSON<br>per channel"]
    C --> D["Liquid views by screen size<br>full / half_horizontal / half_vertical / quadrant"]
    D --> E["TRMNL device<br>(trmnlp push)"]
```

- The transform fetches the EPG itself (`polling_url` empty) — declarative polling is infeasible here: the 21.7 MB EPG served as `text/plain` reaches a transform as one string, and `json.loads` of it alone peaks ~99 MB against the hosted transform VM's 128 MB / 5 s. Self-fetch + streamed parse measures ~24 MB / 0.2 s.
- `trmnlp test` mocks the transform's own HTTPS requests, so tests stay hermetic.
- Output is device-screen HTML using TRMNL framework CSS classes, not standalone JSON.

## Key Directories

| Path | Purpose |
|---|---|
| `src/` | Everything functional: `settings.yml` manifest, `transform.py`, four `*.liquid` views, `shared.liquid` partial |
| `tests/` | `plugin_spec.rb` — the whole suite; `fixtures/epg.xml` — trimmed XMLTV served by mocks |
| `bin/trmnlp` | Bash shim for the CLI: prefers gem-installed `trmnl_preview`, falls back to Docker `trmnl/trmnlp` |
| `.github/workflows/trmnl.yml` | CI: lint, dockerized test, manual push to device |
| `trmnl-tv-guide/` (nested) | Stray `.git` metadata only — never edit or treat as source |

## Development Commands

| Purpose | Command |
|---|---|
| Install deps | `bundle install` |
| Lint | `trmnlp lint` |
| Test | `trmnlp test --report report` (writes `report/`) |
| Re-record snapshots | `trmnlp test --report report --update` (writes `tests/snapshots/`) |
| Live preview | `trmnlp serve` (auto-reload per `.trmnlp.yml` `watch:` list) |
| Deploy | `trmnlp push --force` (needs `TRMNL_API_KEY`) |
| Sync hosted recipe | `trmnlp pull` (regenerates `src/settings.yml`) |

CI (`.github/workflows/trmnl.yml`) runs lint + dockerized tests on every PR/push to `main` (manual dispatch runs them on any branch); `trmnlp push --force` runs only on manual `workflow_dispatch` from `main`.

## Code Conventions & Common Patterns

- **View filenames are framework magic** (`full`, `half_horizontal`, `half_vertical`, `quadrant`): they map to device screen sizes. Never rename or delete one — the size→view mapping and the publishable-recipe test break.
- **Use TRMNL design-system classes** in views (`layout--col`, `layout--center`, `title--large`, `title_bar`); see existing placeholders in `src/full.liquid`.
- **`src/settings.yml` is a mirror of the hosted recipe** — `trmnlp pull` overwrites local edits. Intentional changes go through the TRMNL web UI or are accepted as regenerated.
- **`My Plugin` is a rename chain**: `settings.yml` `name:`, the `title_bar` `<span class="title">` in all four views, and `RSpec.describe 'My Plugin'` in `tests/plugin_spec.rb` must change together.
- **Custom fields** declared in `settings.yml` need values in two places: `.trmnlp.yml` `custom_fields:` and the `custom_fields` let in `tests/plugin_spec.rb`.
- `settings.yml` booleans are quoted strings (`dark_mode: 'no'`), not YAML bools.
- `transform.py` must define `def run(input)`; the transform runs automatically whenever the file exists (`transform_runtime: disabled` in `.trmnlp.yml` turns it off).
- `.trmnlp.yml` `{{ env.VARIABLE }}` interpolation is the only environment mechanism.
- Ruby files start with `# frozen_string_literal: true`.

## Important Files

- `src/settings.yml` — plugin manifest: polling config, name, refresh cadence, custom fields
- `src/*.liquid` — device views; `src/shared.liquid` — partial shared across views
- `src/transform.py` — the transform: streams the Freeview EPG, returns a JSON-serialisable value (`run(input)` receives the `trmnl` namespace). On fetch/parse failure it returns `channels: []` plus `error: epg_unavailable` for the views' error state.
- `tests/fixtures/epg.xml` — trimmed XMLTV around a fixed clock; served by the spec's mocks
- `.trmnlp.yml` — local dev config: watch list, custom-field test values, variable overrides
- `tests/plugin_spec.rb` — suite entry; doc link `https://github.com/usetrmnl/trmnlp#testing-plugins`
- `bin/trmnlp` — CLI shim (pin Docker image tag `trmnl/trmnlp` here if pinning)

## Runtime/Tooling Preferences

- Ruby via mise (`mise.toml`: `ruby = "latest"`); CI pins 4.0. Bundler for deps (`Gemfile`, lock bundled with 4.x).
- The `trmnl_preview` gem (0.35.0) supplies RSpec, Capybara/Selenium rendering, and the preview server — there is **no in-repo rspec/rubocop config**; lint and test semantics are owned by the tool, not the repo.

## Testing & QA

- Single spec `tests/plugin_spec.rb`: `it_behaves_like 'a publishable recipe'` renders every view at all device sizes, simulates a failing API, iterates select options, and asserts no page errors or leaked values.
- HTTP stubbing is in-memory via the `mocks` let: URL glob → response, and a transform's own requests need `mocks:` passed to `trmnl.transform` / `trmnl.render` directly. The fixture lives in `tests/fixtures/epg.xml`.
- Local runs need two brew deps the Docker image bundles: `brew install libfaketime imagemagick` (frozen clock for `now:`; PNG post-processing).
- Snapshot pixel-regression is available (`expect(trmnl.render(mocks:, custom_fields:)).to match_snapshot`) but commented out; `--update` records to `tests/snapshots/`.
- No coverage tooling; the publishable-recipe gate in CI is the quality bar. Verification for template changes: `trmnlp test --report report`, inspect `report/` screenshots.
