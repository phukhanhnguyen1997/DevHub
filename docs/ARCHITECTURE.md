# Architecture

SwiftPM executable `DevHub`, sources in `Sources/DevHub/`.

| File | Role |
|---|---|
| `DevHubApp.swift` | App, menu bar, global hotkey wiring, launch at login |
| `RootView.swift` | Tabs, `AppState` (tab, toolKind, palette) |
| `Models.swift` | `Profile`, `RunState`, JSON store, Keychain `Vault`, `shell()` |
| `ConnectionManager.swift` | Process/PTY core, re-auth, auto-start, recover, gcloud auth check |
| `ConnectionsView.swift` | Profile list/editor, auth banner, copy-connection menu |
| `NotesStore.swift` / `NotesView.swift` | SQLite FTS5 index, tags, backlinks, chips + TOC UI, grouped Cmd+K `PaletteView` |
| `Markdown.swift` / `BlockEditor.swift` | Markdown renderer; block editor (`SegCodec`) |
| `DataViews.swift` | DB Query, Ports, Vault views |
| `Shortcuts.swift` | `ShortcutStore` (UserDefaults `shortcutMap.v1`), key recorder, Settings view |
| `TodoView.swift` | `TodoStore` (SQLite `todos.sqlite`: `todos` (incl. `status`) + `todo_subs` + `todo_links` + append-only `todo_log`), Todos UI |
| `SkillWiki.swift` / `SkillWikiView.swift` | Wiki model (`WikiEntry`, lenient Codable), `SkillCatalog` (installed skills + SHA256), pure `wikiSearch`, `SkillWikiStore`, `WikiCLI` (`DevHub --wiki`), Wiki UI. One JSON per skill in `skill-wiki/` |
| `SkillStats.swift` / `SkillsView.swift` | `SkillAnalyzer` (pure: parses `skill.invoked` + the events after it into `SkillRun`, scores them), `skillRows` aggregation, `SkillScan` (per-session cache `skill-cache.json`), `SkillStore` (ratings in `skills.sqlite` → `skill_ratings`), Skills UI. Other tools plug in by producing `SkillRun`s |
| `Clipboard.swift` | `ClipStore` (SQLite `clipboard.sqlite` + `ClipImages/`, retention, type classification), view, Carbon global hotkey (⌃⌥K) |
| `ToolsView.swift`, `ToolsExtra.swift`, `Converters.swift` | All dev tools |

## Todo CLI bridge
`TodoBridge.swift` owns the todo schema (`ensureSchema`, incl. `todo_sub_notes`) and the write operations. The app binary doubles as the CLI: `Launcher.main` (in `DevHubApp.swift`) runs `TodoBridge.runIfRequested` for `DevHub --todo ...` and exits before any GUI starts; `build.sh` ships a `devhub-todo` wrapper and symlinks it into `~/.local/bin`. `TodoStore` watches `todos.sqlite` (DispatchSource, 300ms debounce) and reloads when another process writes. The bridge is tool-agnostic: it knows nothing about who calls it.

## Re-auth flow
Each profile runs its command through `/usr/bin/script -q /dev/null zsh -lc <cmd>` so a PTY exists. Output is matched against per-profile regexes (defaults: `Password:`, `reauthenticat`, `SASL authentication failed`, `Unauthorized`, `session expired`). On match: state becomes `needsReauth`, a notification is shown (`osascript`), and the saved password from Keychain is written to stdin.

## Data locations
`~/Library/Application Support/DevHub/`: `profiles.json`, `db.json`, `notes.sqlite`, `Notes/` (default notes folder).
UserDefaults: `notesFolder`, `restoreLast`, `lastSession`, `pinnedNotes`.

## Constraints
- DB Query shells out to `psql`/`mysql`; passwords via `PGPASSWORD`/`MYSQL_PWD`; read-only via `DBQueryView.isReadOnly` + `PGOPTIONS`.
- XCTest/Swift Testing unavailable under CLT: `run-tests.sh` compiles app sources (minus `DevHubApp.swift`) with `Tests/main.swift`.
- Launch at login (SMAppService) may fail for an ad-hoc app outside /Applications.
- Hotkey, clipboard and several UI features are build-verified, not runtime-tested.
