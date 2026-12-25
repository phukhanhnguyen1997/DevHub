# DevHub

Native macOS (SwiftUI) developer utility: tunnel manager, markdown notes with Cmd+K search, DB quick query, vault, port monitor and dev tools.

## Features
- **Connections**: manage `cloud-sql-proxy` / `gcloud compute start-iap-tunnel` commands; connect/disconnect per profile or group; status, logs, port-conflict detection; auto re-auth (password from Keychain injected via PTY, global Google work password via the shield button, auto `gcloud auth login` on expiry); auto-start, restore last session, recover after wake/network change; gcloud/ADC expiry banner; import/export profiles; copy connection strings.
- **Notes**: note chips on top, sticky table of contents, links menu, grouped ⌘K results, Notion-style Page editor (`/` menu, live styling, 5s autosave), import/create `.md`, FTS5 search, tags, pin, outline, `[[wiki links]]`, backlinks, block-based editor, "Make profile" from shell code blocks, optional "Include subfolders" scope.
- **Todos**: List (by date or priority) / Board (To do, Doing, Done, drag and drop) / Calendar (month, week) layouts, collapsible cards with Expand all / Collapse all, todo list with a detail modal (title, description, sub-item checklist with live % progress, DONE button enabled only when every sub-item is ticked, links to other todos with searchable notes), priority and due date, permanent SQLite storage (`todos.sqlite`, soft delete only), Done log grouped by day, full Activity log, search and date-range filter (today to all time, or custom).
- **Todo CLI** (`devhub-todo`, installed to `~/.local/bin` by `build.sh`): any script or agent can create a todo with sub-items and append timestamped reports per sub-item; the Todos tab updates live and shows them as a per-sub-item timeline (long notes clamp to 2 lines, tap to expand; notes are searchable).
  ```
  devhub-todo create --title "Release" --subs "Step 1,Step 2"
  devhub-todo sub --todo "Release" --step "Step 1" --status done --note "Wrote docs/spec.md"
  devhub-todo status --todo "Release"
  ```
  `--status` is `started|done|rework|blocked|note` (`done` ticks the sub-item, `rework`/`blocked`/`started` un-tick it; `started` moves the todo to Doing). The todo DONE button stays a human decision. `--note -` reads stdin, `--author` labels the writer, `DEVHUB_TODO_DB` overrides the database path.
- **US Review**: follow or unfollow User Stories, see their PRs and review runs live (two-pane view), and act on drafts: Post, Pending, Edit, Drop (reason required), Chat in Warp, Recheck, Sync, Add to US, Stop now, Approve/Reject proposals, plus the Polling ON/OFF switch. A health chip opens the run-health sheet (failed and stuck runs, edit/drop rate per skill). The sidebar badge counts drafts awaiting a decision; DevHub posts a notification when a review finishes or fails, and a tap opens the tab on that PR. DevHub only **reads** the engine's SQLite (`~/Library/Application Support/DevHub/us-review.sqlite`, read-only); every action runs the `us` CLI (`~/.local/bin/us`). Requires the engine from [us-review](https://github.com/phukhanhnguyen1997/us-review): install with its `bin/install.sh`. The tab UI is Vietnamese (technical terms such as Post, Pending, draft stay English); each draft shows its Vietnamese copy with a toggle to the English text that gets posted. Until the engine is installed the tab shows "Chưa cài engine".
- **Clipboard**: SQLite-backed history (text, images, files), filter by type (Text/Image/File/Link/Email/Color), retention 1d/3d/7d/14d/1 month (pinned kept), pin, search, sensitive content masked.
- **DB Query**: read-only psql/mysql queries, saved queries.
- **Ports / Vault**: listening ports; Keychain-backed secrets.
- **Tools**: JSON, Base64, URL, JWT, Hash, UUID/ObjectId/ULID, Password generator, Timestamp (date picker, GMT+7), Regex, Diff, Cron (both directions: cron ↔ English), SQL format, CSV/JSON/INSERT, JSON to TypeScript.
- **Skills → Wiki**: searchable use-case wiki of every installed skill (examples, when to use / not, invocation, related). `devhub-wiki status` lists missing/outdated entries; `devhub-wiki stamp <name>` marks an entry current after you update it.
- **Skills**: observes skill calls made in Copilot CLI (read from `~/.copilot/session-state`): count, you-vs-auto split, 30-day sparkline, an outcome score (tool failures, rework, completion), your 👍/👎 per run, and a "needs review" flag.

## Shortcuts

All tab and tool shortcuts are customizable in **Settings (⌘,)**: click a shortcut and press new keys (Esc cancels, Delete clears, clashes are resolved automatically). The sidebar can be reordered by drag and drop; the order is remembered.

Defaults:
- `⌘1`…`⌘9` jump to tab (Connections, Notes, Todos, Clipboard, DB Query, Ports, Vault, Tools, Skills); see the **Go** menu
- `⌃⌘1`…`⌃⌘9` open tool (JSON Format, JSON minify, Base64, URL, JWT, Hash, UUID, Password, Unix Timestamp)
- `⌘K` command palette (notes, actions, generators, epoch → GMT+7)
- US Review tab (only while it is focused): `↑`/`↓` previous/next draft, `P` Post, `G` Pending, `C` Chat in Warp, `E` Edit, `D` Drop; single keys, rebindable in Settings
- `⌃⌥K` global hotkey: summon app and open palette

## Repository

Local path: `/Users/admin/Documents/personal/DevHub`. Remote: `git@github-personal:phukhanhnguyen1997/DevHub.git` (personal GitHub account, SSH host alias `github-personal`).

## Build and run
Requires only Command Line Tools (no Xcode).
```
./build.sh          # builds DevHub.app (ad-hoc signed)
open DevHub.app
./run-tests.sh      # logic self-tests
```
`SDKROOT` is pinned to `MacOSX26.sdk` because newer SDKs lack the SwiftUI macro plugin.

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and [docs/CHANGELOG.md](docs/CHANGELOG.md).
