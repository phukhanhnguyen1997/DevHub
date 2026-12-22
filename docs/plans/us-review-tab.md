# Plan: US Review tab (DevHub UI for the us-review engine)

Goal: a new **US Review** tab where Khanh follows or unfollows User Stories, sees their PRs and review runs live, and acts on drafts and proposals. Actions are Post, Pending, Edit, Drop, Chat, Recheck, Sync, Add to US and Stop now, plus the Polling ON/OFF switch. DevHub only reads the engine's SQLite; every action runs the `us` CLI.

Engine plan: `~/Documents/ai-data/plans/2026-12-20-us-review-automation-plan.md`.
- Hard dependencies: engine Tasks 1, 4, 6, 7, 9 and 10 (schema + CLI).
- UI contract (spines win): `docs/ux/us-review/DESIGN.md`, `docs/ux/us-review/EXPERIENCE.md`, `docs/ux/us-review/mockups/key-screens.html`.

## As-is
- `Sources/DevHub/RootView.swift:4`: `enum Tab` has 9 cases. `icon`, `group` and `tint` are switches (around lines 7–40). `Tab.defaultOrder` drives the sidebar. Saved order + new cases are merged at line 53.
- `Sources/DevHub/Shortcuts.swift`:
  - line 42: `ShortcutStore` persists `shortcutMap.v1`
  - line 53: `defaults()` gives `tab.*` = ⌘1…⌘9 by `defaultOrder` index. A 10th tab would get "10", which is not a valid key.
  - line 64: `set` returns the bumped id on a clash
  - line 115: `ShortcutRecorder` rejects keys without ⌘/⌃/⌥
- `Sources/DevHub/TodoView.swift:55-80`: `DispatchSource` watcher on `todos.sqlite` (`.write/.extend/.attrib`), with a 300 ms debounce → `reload()`. It uses `import SQLite3` directly.
- `Sources/DevHub/Notifier.swift:21`: `post(title, body, tab:, profile:)` puts `userInfo["tab"]`. Lines 39–46: a tap posts `.devhubOpenTarget` with the userInfo.
- `Sources/DevHub/DevHubApp.swift:9-10`: CLI dispatch (`TodoBridge`, `WikiCLI`). No URL scheme is registered.
- `build.sh` (CLT, SDK pinned) and `run-tests.sh` (all sources except `DevHubApp.swift` + `Tests/main.swift`, `check(ok, name)`).

## Confirmed decisions
- Approach C: engine-owned SQLite at `~/Library/Application Support/DevHub/us-review.sqlite`, opened **read-only** by DevHub (`SQLITE_OPEN_READONLY`). DDL = engine design §11 (confirmed 2026-12-21). **This repo adds no tables or columns.**
- UI = bmad-ux direction A (two-pane), final 2026-12-21:
  - no dark mode
  - long draft body clamped to 3 lines + "Show more"
  - English labels
  - muted text `#6e6e73`
  - Stale disables Post/Pending
  - "🔒 Chatting in Warp" lock
  - STOPPED group at the bottom with Follow again/Dismiss
  - Missed list only after Polling ON or Sync
  - Reopened banner
  - Proposals Approve/Reject
  - Drop requires a reason
  - Health sheet without run counts
- Single-key shortcuts ↑/↓ P G C E D, only for `usreview.*` ids and only while the tab is focused. Rebindable in Settings.
- Notifications are posted by DevHub. A tap opens the tab and selects the PR.

## Tasks
1. **Tab + shortcuts**
   - Add `Tab.usReview = "US Review"` (icon `checkmark.bubble`, group Work, tint teal) as the last enum case (`defaultOrder = allCases`, `RootView.swift:6`).
   - `defaults()`: only the first 9 tabs get ⌘1…⌘9.
   - Add `usreview.next/prev/post/pending/chat/edit/drop` (↓ ↑ p g c e d, no modifiers).
   - `ShortcutStore.load`: merge missing default ids into a saved map (do not overwrite user bindings).
   - `ShortcutRecorder`: allow no modifier when `id.hasPrefix("usreview.")`.
   - Tests:
     - a saved map without `usreview.post` gets `p` after load;
     - a saved user binding is kept;
     - the 10th tab has no default combo;
     - the recorder rule function `allowsBare("usreview.post") == true` and `("tab.notes") == false`.
2. **`USReviewStore` (new `Sources/DevHub/USReviewStore.swift`)**
   - Read-only sqlite. `reload()` loads US list, PRs per US (from `pr_us` join `prs`), latest runs, drafts by PR, proposals, `kv.polling`, last `tick_log`.
   - Watches **both** `us-review.sqlite` and `us-review.sqlite-wal` (create the watcher when the file appears; re-arm on delete/rename), with a 300 ms debounce.
   - Pure helpers (tested):
     - `groupUS(rows) -> (active, stopped)`: stopped = `state in (stopped, auto-stopped)` and `dismissed_at == nil`, newest stop first
     - `prBadge(pr, runs, drafts) -> .running|.chatting|.missed|.needsAction(n)|.reviewed|.waitingSettle`
     - `draftActions(draft) -> enabled set`: stale → no post/pending
   - Tests feed fixture rows.
   - If the DB is missing: show an empty state "Engine not installed — run `us-review/bin/install.sh`".
3. **CLI runner (`USReviewCLI`)**
   - `run(_ args: [String]) async -> (code, stderr)`. Resolves `us` from `~/.local/bin/us`; runs it via `Process` off the main thread.
   - A non-zero exit shows the stderr line in an inline banner. Exit 3 (stale) is shown as "Line moved — draft marked stale".
   - Mapping:
     - Follow → `follow`; Unfollow → `unfollow`; Sync PRs → `sync`; Add to US → `link <url> <KEY>`
     - Review / Recheck → `review` / `recheck`; Stop now → `stop-runs [--pr]`
     - Post / Pending → `draft <id> post|pending`
     - Edit → write a temp file, then `draft <id> edit --body-file`
     - Drop → `draft <id> drop --reason`; Chat → `chat <id>`
     - Approve / Reject → `proposal <id> approve|reject`
     - Polling → `polling on|off`; Dismiss reopen → `dismiss-reopen`; Note → `note`
   - Test: `argv(for: .drop(id: 7, reason: "dup"))` == `["draft","7","drop","--reason","dup"]` (one case per action enum).
4. **View (`Sources/DevHub/USReviewView.swift`)**, per EXPERIENCE.md and key-screens:
   - **Left pane:** Follow field, US rows (key, title, status, PR count, badge), the Missed section, STOPPED group.
   - **Toolbar:** Polling toggle + "Stop now" + Health button.
   - **Right pane:** US header (Jira status, Sync PRs, Reopened banner), PR cards (repo#n, title, run state, Stop now on running), drafts (3-line clamp + Show more, `path:line` mono chip, severity, actions; inline Edit; a Drop sheet with a required reason), the Proposals section, Related PRs with "Add to US".
   - **Chat lock:** while `prs.chat_session != nil`, all draft actions of that PR are disabled and the "🔒 Chatting in Warp" pill is shown.
   - Keyboard shortcuts are routed only when this tab is selected and no text field is focused.
   - Tokens from DESIGN.md (contrast ≥ 4.5:1).
5. **Health sheet + notifications**
   - Health reads `us health --json` (failed runs, stuck runs, per-skill edit/drop rate, last tick).
   - On reload, diff runs. A run that turned `ok` triggers `Notifier.post("<US> · <repo>#<n>", "<k> drafts", tab: .usReview, profile: nil)` with an extra `userInfo["pr"] = "<repo>#<n>"`; `failed` triggers "Review failed".
   - The `.devhubOpenTarget` handler selects the tab, then the US and PR.
   - Test: the pure `newlyFinished(old, new) -> [Run]` helper.
   - Do not notify on the first load.
6. **Docs, build, release**
   - Update README (US Review section + dependency on the engine), ARCHITECTURE (store, watcher, CLI), CHANGELOG.
   - Run `./run-tests.sh` and `./build.sh`.
   - Manual check against key-screens (screenshots go to `~/Documents/ai-data/evidence/us-review-automation/`).
   - Commit `chore: add us review tab` (author `phukhanhnguyen1997 <phukhanhnguyen1997@gmail.com>`) and push to `github-personal:phukhanhnguyen1997/DevHub`.

## Open items
- The mockup copies in `mockups/` still show muted `#8a8a90` and lack the chat lock; DESIGN.md/EXPERIENCE.md win.
- If the engine is installed after DevHub starts, the watcher must pick the DB up (Task 2 covers this through "create the watcher when the file appears").
- Notifications only fire while DevHub is running. Otherwise the engine falls back to `osascript` (engine Task 7), which has no deep link.

## Human Review Checklist (before executing)

- [ ] **Is this needed?** Does every task trace back to a specific AC? For any task that doesn't, is there a clear reason (perf/regression/consistency)?
- [ ] **Reinventing something that already exists?** Does the "As-is" section cite real file:line references, or just vague descriptions?
- [ ] **Proportional abstraction?** Count new files/components vs. new behaviors — is anything superfluous?
- [ ] **Self-decided scope creep?** Any place the plan expands beyond the AC WITHOUT clearly noting it, why, and who needs to confirm it?
- [ ] **Cross-repo/deploy-order risk?** If one repo deploys before another, does the system break, or is it just a missing optional field?
- [ ] **Are the tests real?** Any test that only exists "to have a test" (wouldn't fail if the logic were wrong)?
- [ ] **Any decision that needs human sign-off (design/QA/PO) not clearly flagged as such?**
