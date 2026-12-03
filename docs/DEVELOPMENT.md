# Development

[English README](../README.md) · [中文说明](../README.zh-CN.md) · [Behavior reference](BEHAVIOR.md)

## Build model

IPlan is a standalone native macOS app compiled directly with the Swift compiler supplied by Xcode Command Line Tools. There is no Xcode project, Swift Package manifest, package installation step, or third-party dependency. The deployment target is macOS 13.

From the directory containing `build.command`:

```sh
/bin/zsh ./build.command
open ./IPlan.app
```

The build compiles all source files with optimization, links AppKit and SwiftUI, copies `Info.plist` and `Assets/IPlan.icns`, and applies an ad-hoc signature using `codesign --sign -`. The target architecture comes from `uname -m`; build on the matching Mac for arm64 or x86_64 output. Intel output is not produced by an Apple Silicon build.

The script creates `.build.*` beside itself and removes it on exit. It replaces `IPlan.app` only after compilation and signing complete. Quit a running IPlan before rebuilding. Compiler module caches live in `.cache/` and can be regenerated. The app bundle is generated locally and excluded from source control; it is not a signed/notarized release artifact.

## Command layout

The repository root keeps the two user entry points. Development commands live in `Scripts/`; their Swift implementations live in `Tools/`.

| Command, relative to the project root | Purpose |
| --- | --- |
| `./build.command` | Build the standalone app, including localization generation. |
| `./launch.command` | Open the locally built app. |
| `./Scripts/test.command` | Run all four automated test suites. |
| `./Scripts/verify-ui.command` | Render isolated UI previews and run desktop checks; supports `--readme`. |
| `./Scripts/generate-localizations.command` | Generate language packs; supports `--check` and `--import`. |
| `./Scripts/make-icon.command` | Regenerate app artwork. |

All command files are executable and can also be invoked with `/bin/zsh`. Each resolves the project root from its own location, so it works when launched from another working directory or double-clicked in Finder. App output, caches, and verification data stay at their existing project-root locations, outside `Scripts/`.

## Source map

| File | Responsibility |
| --- | --- |
| `Sources/App.swift` | AppKit lifecycle, main window, mini panel, menu bar/Dock/native menus, day-boundary scheduling, isolated UI capture and desktop checks. |
| `Sources/Core.swift` | Plan/entry/database models, validation, occurrence generation and ordering, JSON disk persistence and backup. |
| `Sources/Workday.swift` | Planning-day calculation, workday settings/response models, weekly modes and AB anchors. |
| `Sources/WorkdayClient.swift` | HTTP requests and shell execution, bounded output, timeouts, process-group cancellation. |
| `Sources/Store.swift` | Observable application state, task actions, saved preferences, workday orchestration/cache, import/export dialogs and log cleanup. |
| `Sources/DataExports.swift` | Transferable plan definitions, completion snapshots, calendar export periods and report encoding. |
| `Sources/Views.swift` | Today, All plans, History, task rows, plan editor, per-plan statistics and native date fields. |
| `Sources/WorkdayViews.swift` | Rollover/workday settings, configuration testing, and unresolved-workday confirmation overlay. |
| `Sources/SettingsViews.swift` | Settings window tabs and app preference controls. |
| `Sources/Localization.swift` | Language selection, typed translation lookup, localized errors, formatting and date display. |
| `Sources/Generated/Localization.generated.swift` | Generated semantic keys and English/Chinese tables. Do not edit directly. |
| `Localization/translations.json` | The editable `key / en / zh` translation table. |
| `Tools/LocalizationCatalog.swift` | Translation-table validation and deterministic JSON/Swift generation. |
| `Tools/GenerateLocalization.swift` | Generate, check, or import the local translation table. |
| `Tools/Fixtures.swift` | Isolated sample database generation; optional `--english` sample titles and notes. Never called on ordinary app launch. |
| `Tools/MakeIcon.swift` | Draws the iconset images and preview. The command packages the iconset with macOS `iconutil`. |

The data flow is `views / menu actions → PlanStore → DiskStore`; `Planner` derives today's occurrences from saved plans, entries, preferences, and the confirmed workday decision. `AppDelegate` manages native windows and refresh events. Configuration exports and completion reports have separate formats and purposes.

`Assets/` contains app artwork. The lowercase `asset/` directory contains the curated README screenshots. Keep generated verification databases and temporary reports out of both.

## Tests

```sh
/bin/zsh ./Scripts/test.command
```

This runs the repository's existing suites:

| Suite | Coverage |
| --- | --- |
| `Tests/main.swift` | Recurrence, ordering, stable task identity, DST, month-end/leap dates, persistence, export periods/formats, rollover, AB rules and configuration compatibility. |
| `Tests/StoreTests.swift` | Complete/reactivate/skip actions, bulk deletion, restart persistence, language, configuration replacement, cleanup, snapshots and failed-save/corrupt-data protection. |
| `Tests/WorkdayTests.swift` | Retry/cache/manual confirmation, stale-result protection, request construction with a mock HTTP transport, real shell execution, timeout and shutdown cancellation. |
| `Tests/LocalizationTests.swift` | Translation schema, duplicate/colliding keys, missing languages, placeholder checks, escaping and deterministic language packs. |

The test runner compiles into a temporary `.test.*` directory and removes it on exit. Suites use temporary data locations. Do not commit ad-hoc test scripts, scratch databases, or test executables. Delete any temporary validation scripts after success or failure.

## UI verification

Build the app first. UI capture requires a macOS graphical login session and briefly opens isolated application windows.

```sh
/bin/zsh ./Scripts/verify-ui.command
```

The full workflow creates generated output under `Verification/`, including separate demo databases, Chinese/English/light/dark view captures, menu descriptions, export examples, and checks. This directory is ignored by Git and is not read as normal user data.

The smoke path uses the real SwiftUI/AppKit views. It renders the selected view into a PNG, without desktop chrome or other applications. Native desktop checks exercise status counts, menu actions and entry placement, language/theme switching, panel visibility and Pin level, settings, hide/reopen behavior, and production export encoders. These are app-view captures, not design mockups or full-screen screenshots.

### Refresh the README screenshots

```sh
/bin/zsh ./build.command
/bin/zsh ./Scripts/verify-ui.command --readme
```

This reuses the existing fixture generator and smoke-capture path, sets English explicitly, and writes six PNGs into `asset/`: Today, panel, weekly editor, workday settings, History, and dark Today. It also runs the existing native desktop checks. Sample task names and notes are English; interface language selection does not translate user-entered titles.

The README mode uses a fresh temporary directory for the fixture executable, demo data, check sidecars, and generated report examples. An exit trap removes it after success or failure. Only the curated PNGs remain in `asset/`. It never opens the ordinary `~/Library/Application Support/IPlan/` database. The HTTP source in smoke mode is injected as a failing local test fetcher, so previewing settings does not contact an endpoint.

For a custom manual preview, the existing app supports `--isolated --smoke-test --preview=<name> --english --light`, with `IPLAN_DATA_DIR` pointing to an isolated demo directory and `IPLAN_SMOKE_OUTPUT` pointing to a PNG file. All three isolation conditions are required to activate smoke mode. Prefer the runner above so temporary output is cleaned consistently.

## Icon generation

```sh
/bin/zsh ./Scripts/make-icon.command
```

Regenerates `Assets/IPlan.icns`, `Assets/IPlan.iconset/`, and `Assets/icon-preview.png`. A build invokes this only if the `.icns` file is absent.

## Translation maintenance

Edit `Localization/translations.json`, the single table with `key`, `en`, and `zh` columns. Run `/bin/zsh ./Scripts/generate-localizations.command` to regenerate the portable JSON language packs and Swift resources. The app uses typed calls such as `L(.tabsToday)`; source-language wording is never used as a lookup key.

The build regenerates these files automatically. Tests and UI verification run the generator's `--check` mode to reject stale output. See the [translation guide](LOCALIZATION.md) for the schema, placeholders, local imports from a future online table, and generated-file rules.

## Repository hygiene

- Keep source, tests, tools, scripts, docs, app artwork, and curated `asset/` screenshots in the repository.
- Keep `.cache/`, `.build.*`, `.test.*`, `IPlan.app/`, generated `Verification/` output, personal databases, backups, and exported completion reports out. The root `.gitignore` covers these known paths and default export names.
- Use relative repository paths in docs and script-root-relative paths in commands. The `~/Library/Application Support/IPlan/` location documents normal macOS storage without naming a user's home directory.
- Do not publish personal HTTP URLs, credentials in headers, private script paths, or a copy of the live database. Plan-configuration exports intentionally exclude source credentials but can still contain personal task names and notes.

IPlan is licensed under the [BSD 3-Clause License](../LICENSE). The copyright notice and complete terms are included in the repository's `LICENSE` file.
