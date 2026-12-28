---
name: DevHub · US Review
status: final
updated: 2026-12-21
sources:
  - ~/Documents/ai-data/designs/2026-12-20-us-review-automation-design.md
---

# DevHub · US Review — Experience Spine

## Foundation

Desktop macOS only, light appearance only (a deliberate choice, not a gap). A new tab inside DevHub (native SwiftUI), listed in the sidebar's WORK group. No separate UI system: native SwiftUI controls (Toggle, Button, TextField, sheet) styled with DevHub's existing tokens; `DESIGN.md` is the visual identity reference.

Single user (Khanh), personal internal tool, but every posted comment goes to GitHub under his name. That is why the tab is a decision surface: the engine (`us-review` repo, `us` CLI) reviews and drafts; this tab shows state and sends Khanh's decisions back through the CLI. Engine behaviour (matching, routing, settle window, stop rules) is defined in the source design doc and is not restated here.

UI labels are Vietnamese (Khanh finds an all-English tab tiring). Technical terms stay English: US, PR, draft, Post, Pending, Recheck, Review, Sync, polling (Polling ON/OFF), Chat in Warp, End chat, skill, dossier, run, severity names, SHAs, repo names, Jira keys, `path:line`. GitHub comment bodies are English; each draft also carries a Vietnamese copy for reading (see Draft card).

Composition reference: [`mockups/directions-A.html`](mockups/directions-A.html), direction **A · Two-pane** and its state variant (B and C remain in the file for history; only A was chosen). The remaining surfaces are in [`mockups/key-screens.html`](mockups/key-screens.html) (screens 1–10), signed off by Khanh on 2026-12-21. The "💬 Chatting in Warp" state is spine-only.

## Information Architecture

| Surface | Reached from | Purpose |
|---|---|---|
| Header bar | Always visible at the top of the tab | Polling switch, "■ Stop now (n)" while runs are active, last poll time, Health chip, Paste PR link, Follow US |
| Banner slot | Under the header, when a tab-wide condition holds | Polling OFF (+ Turn on); engine errors such as Jira 401 (+ Retry) |
| US list (left pane) | Tab open | FOLLOWED group: every followed US as a row (key, Jira status, name, count chips). STOPPED group at the bottom (collapsible): unfollowed and auto-stopped US, read-only (key-screens §3). Selecting a row drives the right pane |
| Reopened banner | Inside a STOPPED row, when the engine reports a stopped US moved back before `DEVELOPED` | "Reopened → Follow again?" with Follow again / Dismiss |
| US detail (right pane) | Selected US row | US header (Sync PRs, Review all new, Unfollow), Proposals section, Missed while OFF group (only after Polling ON or Sync PRs), PR cards |
| Proposals section | Top of US detail, only when the US has pending proposals | Dossier updates proposed by the agent; Approve / Reject |
| PR card | US detail | One open PR of the US with its state; expands to show its drafts inline |
| Draft card | Inside an expanded PR card | One drafted comment / reply with its decision buttons |
| Health sheet | Click the Health chip | Rule-based run health (failed runs, stuck runs, edit/drop rate per skill) |
| macOS notification | Engine finishes a run with drafts | Deep-links into the tab with the US selected and the PR expanded |

Modal depth is one: only the Health sheet and the "which US?" picker for an unresolved pasted link are modal. Everything else (Edit, Drop reason, Show more) happens inline in the card.

## Voice and Tone

Microcopy. Brand posture lives in `DESIGN.md`. The UI speaks Vietnamese with the English terms listed above; the English examples below show the intent, the shipped strings are their Vietnamese versions (e.g. "Không còn gì cần duyệt", "Polling đang OFF. Push và PR mới sẽ không được nhận.", "Lý do (bắt buộc)", "💬 Đang chat trong Warp"). Vietnamese has no plural: "1 draft", "4 draft". Engine stderr cannot be translated, so failures show "Lỗi: " + the raw engine line; exit 3 shows "Dòng đã dịch chuyển — draft bị đánh dấu cũ".

| Do | Don't |
|---|---|
| "Nothing left to approve" | "All done! 🎉 Great job!" |
| "Polling is OFF since 09:40. New pushes and PRs are not picked up. 1 PR was missed." | "Warning: automation disabled" |
| "Line 58 changed in a new push (a1c9e2f → 7f03b6d). Re-check before posting." | "Draft invalid" |
| "New push since review", "Missed while polling OFF", "Not reviewed" | Engine jargon such as "event id", "cursor", "tick" |
| Counts and verbs: "4 drafts · 1 blocker", "Review all new (2)" | Vague states: "Some items need attention" |
| Name the fix in errors: "Jira returned 401. Check Jira credentials, then Retry." [ASSUMPTION copy] | Raw stack traces in the UI |

## Component Patterns

Behavioural rules. Visual specs live in `DESIGN.md.Components`.

| Component | Behavioural rules |
|---|---|
| Polling switch | Toggling calls `us polling on|off`. OFF unloads the engine's schedule: no GitHub/Jira calls, no AI credits; in-flight runs finish unless stopped. Drafts stay fully usable while OFF. |
| Stop now | "■ Stop now (n)" sits right of the Polling switch, visible only while ≥ 1 run is active (n = active runs); it stops all in-flight runs. Each running PR card also has its own "■ Stop" that stops only that run. Stopping does not change Polling. A stopped run leaves no drafts and the PR returns to its previous state. |
| Health chip | Shows "● Healthy" or "● N warning(s)" from the engine's run log. Click opens the Health sheet. |
| Paste PR link field | Accepts a PR URL (e.g. copied from group chat). If the PR's key resolves to a followed US, the US is selected and the PR card expanded. If it does not resolve, a picker of followed US asks "Which US does this PR belong to?"; choosing one calls `us add-pr <url> <US>`. |
| Shortcuts | Active only when the US Review tab has focus and no text field is editing. Defaults: ↑/↓ select previous/next draft, **P** Post, **G** Pending, **C** Chat in Warp, **E** Edit, **D** Drop (opens the reason field; it does not drop). A shortcut does nothing when its button is disabled (e.g. P / G on a Stale draft). All seven are registered in DevHub's `ShortcutStore` and rebindable in Settings (⌘,) → section "US Review". See Interaction Primitives for the store changes. |
| Follow US field + button | Takes a Jira key (`OMPBLINK-…`); calls `us add <KEY>`. The new row appears via live reload. |
| US row | Click selects it. Count chips are read-only summaries (PRs, drafts, blockers, changed, missed). Sidebar badge on "US Review" = drafts awaiting a decision across all US [ASSUMPTION: meaning of the badge]. |
| Reopened banner | Shown on the STOPPED row of a US the engine reports as reopened. "Follow again" calls `us add <KEY>` and moves the row to FOLLOWED; "Dismiss" calls `us reject <id>` and the row stays in STOPPED without the banner. |
| US header | **Sync PRs** fetches all currently open PRs of the US (not only since the last cursor) and lists them with states; it never starts a review. **Review all new (n)** starts reviews for every PR in "Not reviewed" or "New push since review", immediately. **Unfollow** calls `us stop <KEY>`. |
| Proposals section | One row per pending proposal (dossier update). **Approve** → `us approve <id>`; **Reject** → `us reject <id>`. Only approved proposals change the dossier. Hidden when empty. |
| PR card | Click the chevron or title to expand/collapse its drafts. Exactly one state chip, chosen from the PR states below. Review / Recheck buttons run immediately (they bypass the settle window). |
| Draft card | Shows the Vietnamese copy (`drafts.body_vi`) by default; a "Xem bản EN" / "Xem bản VI" link per draft switches to the English body that gets posted. No Vietnamese copy (older engine db, or cleared by an edit) → English body plus a grey "Chưa có bản VI" pill, no toggle. Body clamps to 3 lines; "Xem thêm" expands in place ("Thu gọn" collapses). Inline Edit always edits the English body ("Sửa bản EN, bản này sẽ post lên GitHub"). Actions below. Card disappears from the list once posted, sent to pending, or dropped (live reload). |
| Health sheet | Read-only except per-row Retry (failed) and ■ Stop (stuck). Lists failed runs, stuck runs, and edit/drop rate per skill. No daily run counts and no per-US budget anywhere. |
| Missed while OFF group | Appears only after Polling turns ON or after **Sync PRs** (the engine makes no GitHub calls while OFF, so nothing can be listed during OFF). Lists PRs of the US updated while OFF, each with **Recheck** (`us recheck <PR-url>`). The banner while OFF never shows a missed count. |

### PR states (one chip per PR card)

| State | When | Card shows | Action |
|---|---|---|---|
| Drafts ready | Reviewed; drafts await decision | "N drafts · N blocker" (red if any blocker, else blue), muted "reviewed @ <sha>" | Expand to decide |
| Running | A review run is in progress | "⟳ Running… <skill>", muted "started N min ago" | **■ Stop** stops this run only |
| New push since review | Head SHA changed after the last review | "New push since review", muted "N draft(s) · N new commits". Automated review starts only after 10 min with no new push (settle window), so a burst of pushes gives one review of the last SHA | **Review** runs now |
| Not reviewed | Found (by Sync PRs or polling) but never reviewed | "Not reviewed" | **Review** |
| Missed while polling OFF | Updated while polling was OFF; not run automatically | "Missed while polling OFF" | **Recheck** (`us recheck <PR-url>`) |
| Needs manual review | No review skill routes this head (e.g. a qa-workspace PR touching only README or config) | "👀 Cần bạn tự review" (help: no AI skill for these file types) | **Mở PR** opens GitHub; **Đã review xong** (`us mark-reviewed <prId>`) marks the head reviewed. A new push routes again. |
| Drafts to post | The PR has open drafts | "N draft · k blocker" | **Post tất cả (N)** opens a confirm ("Post N draft (k blocker) lên repo#n thành 1 GitHub review?", plus pending comments and stale skips when present), then runs `us post-all <prId>`: one GitHub write (a single GraphQL mutation) posts the review with event COMMENT plus any replies/resolves, so the author gets one notification. Stale drafts are skipped; errors show under the card. The call may run up to 5 minutes (other `us` calls: 60s); drafts are marked posted from the mutation's result. |
| Stale drafts | A draft's line no longer matches the PR head | "⚠ Đã cũ" on the draft, "N đã cũ" on the card | One PR-level **Fetch & check lại** (`us refresh <prId>`, seconds, no AI) re-checks every draft; matching ones become postable. Only if drafts stay stale: **Recheck bằng AI** (one AI run for the PR) or **Bỏ**. Drafts have no per-item Recheck. |
| Related PR | US key appears only in the PR body; the engine does not review it | Muted card, "Related · key only in body" | Primary **Add to US** (`us add-pr <url> <US>`). No Review button until added; after that the card becomes a normal "Not reviewed" PR with **Review** |
| Belongs to 2 US | PR resolves to two followed US | Extra chip "⚠ PR belongs to 2 US" on the card and its drafts; reviewed for both | None |
| Chatting in Warp | Khanh opened Chat in Warp for a draft on this PR | "💬 Chatting in Warp" chip + "■ End chat" (spine-only, not mocked). Every action on the card and its drafts stays enabled, so Khanh can decide here or ask the chat to post; a draft decided on one side is rejected on the other as "not open". Automated runs and "Review all new" skip the PR until the chat ends | All, unchanged |

### Draft card actions

| Action | Rule |
|---|---|
| **Post** | Posts this one comment now via the engine's poster. Poster re-validates `path:line` against the current head first; on mismatch it refuses and the draft turns Stale. Disabled on a Stale draft. |
| **Pending** | Adds the comment to Khanh's GitHub pending review on the PR (creates one if none). Same re-validation. Disabled on a Stale draft. |
| **⌘ Chat in Warp** | Opens Warp and auto-runs the resume command of the draft's named review session. The PR card shows "💬 Chatting in Warp"; DevHub actions stay enabled (only automated runs wait). When the agent rewrites the draft, the card shows "✎ Updated after chat". Post from either side: Post / Pending here, or ask the chat, which runs `us draft <id> post|pending`. |
| **Edit** | Inline: the body becomes an editable text area inside the card; Save / Cancel. Saving goes through the `us` CLI. |
| **Drop** | Requires a reason: an inline reason field appears; Drop is disabled until the reason is non-empty. Reason is stored for the edit/drop rate in Health. |
| **Recheck** (Stale only) | Primary action on a stale draft; runs a follow-up review of the PR now. A Stale draft offers only **Recheck**, **Chat in Warp** and **Drop**; Post and Pending stay visible but disabled, Edit is hidden. |

Draft card markers: severity pill (blocker / major / minor / nit / question), `path:line` chip, skill that wrote it, "⚠ Stale" with the reason box, "✎ Updated after chat".

## State Patterns

| State | Surface | Treatment |
|---|---|---|
| Polling OFF | Banner slot + header | Switch shows "Polling OFF", muted "Last poll 3 h ago". Banner: "⏸ Polling is OFF since <time>. New pushes and PRs are not picked up." + **Turn on**. No missed count (no GitHub calls while OFF). Drafts, Post, Pending, Sync PRs and Review stay usable. |
| Polling OFF → ON | Banner slot, US detail | Banner clears. Polling resumes from now; the gap is not reviewed. The first poll lists PRs of followed US updated while OFF in a "Missed while OFF" group, each "Missed while polling OFF" with **Recheck**; US rows get "N missed". **Sync PRs** while still OFF produces the same list for that US. |
| Runs active | Header, PR card | "■ Stop now (n)" next to the switch; "■ Stop" on each running card. Both disappear when no run is active. |
| Nothing left to approve | US detail | Green ✓ badge, "Nothing left to approve", meta "All drafts for <KEY> are posted or dropped." Missed / Not reviewed PR cards stay visible above it. |
| No followed US | US list + detail | [ASSUMPTION] Empty list with the helper line "Follow a US by its Jira key above." Detail pane empty. |
| Syncing | US header | "↻ Sync PRs" shows a spinner and is disabled until done; then "· synced just now". |
| Run in progress | PR card | "Running…" chip with spinner and skill name; Review button hidden. |
| Live reload | Whole tab | DevHub watches the engine's SQLite file and re-renders on change. No manual refresh. |
| Engine DB missing / unreadable | Whole tab | [ASSUMPTION] Empty state: "US Review engine not found" with the expected DB path. |
| Jira 401 | Banner slot | [ASSUMPTION copy] Red error banner: "Jira returned 401. Check Jira credentials, then Retry." + **Retry**. Never shows tokens, emails or request headers. Polling state unchanged. |
| GitHub / CLI command failed | Card that triggered it | [ASSUMPTION] Inline error line under the action row with the CLI's first error line; buttons re-enabled. |
| Poster refused (stale) | Draft card | Inline error line "Not posted: line 58 moved in 7f03b6d." then the card turns Stale: ring, "⚠ Stale", box "Line N changed in a new push (old → new SHA). Re-check before posting."; Recheck primary, Post and Pending disabled. |
| Health warning | Header chip | "● N warning(s)" orange; sheet lists the failing items. |

## Interaction Primitives

- **Read-only DB, CLI for writes.** DevHub opens `~/Library/Application Support/DevHub/us-review.sqlite` read-only and live-reloads on change (as Todos does). Every button calls the `us` CLI. DevHub never writes to the DB or to GitHub itself.
- **No optimistic updates** [ASSUMPTION]. A button shows a busy state until the CLI returns; the result appears via live reload.
- **Chat in Warp.** Opens Warp with the draft's session resume command already running; DevHub stays where it was.
- **Notification deep-link.** The engine posts a macOS notification such as "OMPBLINK-40304 · frontend#3775: 4 drafts, 1 decision". Clicking it brings DevHub forward, opens US Review, selects the US and expands the PR.
- **Keyboard.** ↑/↓ P G C E D act on the selected draft (see Component Patterns → Shortcuts). Standard macOS focus/Tab navigation works on all controls.
- **Shortcut registration.** Action ids `usreview.prevDraft`, `usreview.nextDraft`, `usreview.post`, `usreview.pending`, `usreview.chat`, `usreview.edit`, `usreview.drop` in `ShortcutStore` (`Sources/DevHub/Shortcuts.swift`), shown in `SettingsView` as a "US Review" section with `ShortcutRecorder` rows. Today's store needs four changes for this: (1) `defaults()` adds the seven with no modifier; (2) `init` merges missing default ids into a saved `shortcutMap.v1`, otherwise existing installs never get them; (3) `Combo` / `.shortcut()` map arrow keys (`KeyEquivalent.upArrow` / `.downArrow`); (4) `ShortcutRecorder` accepts single keys with no modifier **only** for `usreview.*` ids (all other ids still require ⌘, ⌃ or ⌥). Single-key `usreview.*` shortcuts fire only while the US Review tab is focused and no text field is editing. Clash handling stays as is (a clashing combo is taken from the other action).

## Accessibility Floor

Behavioural. Contrast values live in `DESIGN.md.Colors`.

- Every status is text, never colour alone (pills and chips carry their word).
- Every control is a native SwiftUI control with an accessibility label that includes context, e.g. "Post draft, blocker, weight-edit.component.ts line 142".
- "Xem thêm" / "Thu gọn" toggles are reachable by keyboard and announce expanded state.
- Drop's required reason field is labelled and focused when it appears.
- Running spinners have an accessibility value ("Running spec-review").
- Notification deep-link lands focus on the expanded PR card.

## Safety gates

- Nothing reaches GitHub without Khanh pressing **Post** or **Pending** on that draft. No auto-submit, no "fix looks good" replies, no batch post in the UI [ASSUMPTION: batch post not offered in UI; the CLI has `all p` / `all g`].
- Agent runs cannot write to GitHub; only the poster can, and only from a Post / Pending decision.
- Poster re-validates `path:line` before every write and refuses stale drafts.
- Owners are tagged inside the GitHub comment body (action + owner, per Khanh's comment rules). There is **no** "copy message for owner"; Khanh tells people in Google Chat himself.
- Turning Polling OFF costs one click and stops all automated calls and credits.

## Health

- Rule-based view over the engine's run log: **failed runs**, **stuck runs**, **edit/drop rate per skill**.
- **Excluded:** daily run counts per US or overall (re-reviewing a PR many times is normal), and any per-US budget (removed from the engine; replaced by the 10-min settle window).
- An AI analysis of the logs comes later (after ≥1 week of data); out of scope here.

## Key Flows

### Flow 1 — Morning review (Khanh, 9:00, three PRs tagged in group chat)

1. Khanh opens DevHub and clicks **US Review** (sidebar badge 7). The header shows "Polling ON · Last poll 2 min ago · ● Healthy".
2. One PR link from group chat has no Jira key; he pastes it into **Paste PR link**. The picker asks "Which US does this PR belong to?"; he picks OMPBLINK-40304. The PR appears as "Not reviewed".
3. On OMPBLINK-40304 he presses **↻ Sync PRs**. Every open PR of the US is listed with its state: frontend#3775 "4 drafts · 1 blocker", bff#912 "Running…", qa-workspace#141 "New push since review", blk-workspace#317 "Not reviewed".
4. He presses **Review all new (2)**; both start immediately and show "Running…".
5. He expands frontend#3775 and works through the drafts: **Post** the blocker, **Pending** the minor, **Edit** a wording inline, **Drop** a nit with the reason "already agreed with PO".
6. The vgm-tolerance question is unclear, so he presses **⌘ Chat in Warp**. Warp opens the review session; after discussing, the agent rewrites the draft and the card shows "✎ Updated after chat". Back in DevHub he presses **Post**.
7. **Climax:** he decides the last draft on the last PR, the list empties, and the pane shows the green ✓ "Nothing left to approve". The owners are already tagged in the comments; he pings them in Google Chat.

Failure: Post on a draft whose line moved → poster refuses, the card turns "⚠ Stale" with "Line 58 changed in a new push (a1c9e2f → 7f03b6d)"; Khanh presses **Recheck** and decides the regenerated draft.

### Flow 2 — Follow a US

1. Khanh types `OMPBLINK-45331` in the Follow field and presses **+ Follow US**.
2. The row appears in the list with its Jira status; the engine prefetches child tickets and seeds the dossier.
3. **Climax:** he presses **↻ Sync PRs** and sees every open PR of the US with its state, none of them reviewed until he chooses.

Failure: key not found or not a Story → [ASSUMPTION] inline error under the field: "OMPBLINK-45331 is not a Story in Jira."

### Flow 3 — Polling OFF → ON with missed PRs

1. At 09:40 Khanh flips the switch to **Polling OFF** before a long meeting. The yellow banner appears; drafts remain usable.
2. While OFF, bff-service#918 of OMPBLINK-45331 gets a push. Nothing runs, no GitHub calls, no credits; the banner shows no missed count.
3. He presses **Turn on** in the banner. Polling resumes from now and the first poll looks back over the OFF window.
4. **Climax:** a "Missed while OFF" group appears with bff-service#918 "Missed while polling OFF" and the US row shows "1 missed"; he presses **Recheck** and the card switches to "Running…" with "■ Stop".

Failure: a run is still in flight when Polling goes OFF → it completes (max run timeout) unless Khanh presses **■ Stop now** next to the switch, or **■ Stop** on that PR card.

### Flow 4 — Sync PRs

1. Khanh selects a followed US and presses **↻ Sync PRs**.
2. The button spins; all currently open PRs of the US load, each with one state chip.
3. **Climax:** he sees "Not reviewed" and "New push since review" PRs he would otherwise have missed, and starts the ones he wants with **Review** or **Review all new (n)**.

Failure: GitHub or Jira error → [ASSUMPTION] inline error in the US header with Retry; previous list stays.

### Flow 5 — Paste a PR link with an unresolved US

1. Khanh pastes a PR URL whose title and branch carry no usable key.
2. The picker opens: "Which US does this PR belong to?" listing followed US.
3. He picks one; DevHub calls `us add-pr <url> <US>`.
4. **Climax:** the US is selected and the PR card appears as "Not reviewed" with **Review**.

Failure: the URL is not a PR → [ASSUMPTION] inline error under the field: "Not a GitHub PR link."

## Open Questions

None. All questions were resolved by Khanh on 2026-12-21 (see `.memlog.md` 22:55 and 23:02).
