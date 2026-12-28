---
name: DevHub · US Review
description: Native macOS (SwiftUI) tab inside DevHub where Khanh follows User Stories, watches AI review runs per PR, and decides each drafted GitHub comment. Inherits DevHub's soft-card look; this file records the tokens as used in direction A.
status: final
updated: 2026-12-21
sources:
  - ~/Documents/ai-data/designs/2026-12-20-us-review-automation-design.md
colors:
  # Light only, by Khanh's choice (no dark mode planned). Baseline from mockups/directions-A.html
  # (direction A, DevHub todos-redesign A / sidebar-redesign A / ai-step-notes), with accent, red,
  # orange, green and muted inks darkened on 2026-12-21 so every text pair is >= 4.5:1.
  # Rendered in mockups/key-screens.html (screens 1-10 use the earlier muted #8a8a90).
  window-bg: '#f6f6f9'
  surface-card: '#ffffff'
  surface-bar: '#ffffff'
  surface-related: '#fbfbfd'
  hairline: '#e4e4ea'
  hairline-inner: '#f0f0f4'
  field-bg: '#eeeef2'
  ink-primary: '#1d1d1f'
  ink-secondary: '#555555'
  ink-muted: '#6e6e73'
  accent: '#0062cc'
  accent-foreground: '#ffffff'
  sidebar-bg: '#e8e5e0'
  sidebar-selected: '#2f6fed'
  mono-chip-bg: '#f3f1ed'
  mono-chip-ink: '#333333'
  red-ink: '#b4232a'
  red-bg: '#fde5e6'
  orange-ink: '#8f4d00'
  orange-bg: '#fff0dc'
  orange-ink-strong: '#7a4700'
  stale-ring: '#f0c36d'
  stale-card-bg: '#fffdf6'
  blue-ink: '#0a5fd0'
  blue-bg: '#e6f0ff'
  purple-ink: '#6c4bd8'
  purple-bg: '#efe9ff'
  green-ink: '#16703a'
  green-bg: '#e2f7e8'
  gray-ink: '#666666'
  gray-bg: '#eeeef2'
  switch-on: '#34c759'
  switch-off: '#d1d1d6'
  banner-bg: '#fff8dc'
  banner-border: '#ecd98a'
  error-banner-border: '#f3c2c4'
  disabled-opacity: '0.4'
typography:
  # SF Pro (system font, -apple-system). Sizes in pt as rendered in the mock.
  tab-title:
    fontFamily: 'SF Pro Text (system)'
    fontSize: 15px
    fontWeight: '700'
  us-heading:
    fontFamily: 'SF Pro Text (system)'
    fontSize: 17px
    fontWeight: '700'
  row-title:
    fontFamily: 'SF Pro Text (system)'
    fontSize: 13px
    fontWeight: '600'
  body:
    fontFamily: 'SF Pro Text (system)'
    fontSize: 12.5px
    fontWeight: '400'
    lineHeight: '1.45'
  meta:
    fontFamily: 'SF Pro Text (system)'
    fontSize: 12px
    fontWeight: '400'
  chip:
    fontFamily: 'SF Pro Text (system)'
    fontSize: 11px
    fontWeight: '600'
  group-label:
    fontFamily: 'SF Pro Text (system)'
    fontSize: 11.5px
    fontWeight: '700'
    letterSpacing: 0.03em
  jira-status:
    fontFamily: 'SF Pro Text (system)'
    fontSize: 10px
    fontWeight: '700'
    letterSpacing: 0.04em
  mono:
    fontFamily: 'SF Mono / Menlo (ui-monospace)'
    fontSize: 11px
    fontWeight: '400'
rounded:
  xs: 4px
  sm: 7px
  md: 12px
  lg: 14px
  full: 9999px
spacing:
  '1': 4px
  '2': 6px
  '3': 8px
  '4': 10px
  '5': 12px
  '6': 14px
  '7': 16px
  list-width: 300px
  pane-padding-x: 16px
components:
  header-bar:
    background: '{colors.surface-bar}'
    border-bottom: '{colors.hairline}'
    padding: '9px 14px'
  polling-switch:
    on: '{colors.switch-on}'
    off: '{colors.switch-off}'
    size: '30x18'
  health-chip:
    healthy-background: '{colors.green-bg}'
    healthy-foreground: '{colors.green-ink}'
    warning-background: '{colors.orange-bg}'
    warning-foreground: '{colors.orange-ink}'
    radius: '{rounded.full}'
  input-field:
    background: '{colors.field-bg}'
    radius: '{rounded.sm}'
  button-primary:
    background: '{colors.accent}'
    foreground: '{colors.accent-foreground}'
    radius: '{rounded.sm}'
  button-secondary:
    background: '{colors.surface-card}'
    border: '{colors.hairline}'
    foreground: '{colors.ink-primary}'
    radius: '{rounded.sm}'
  button-destructive:
    background: '{colors.surface-card}'
    foreground: '{colors.red-ink}'
    radius: '{rounded.sm}'
  button-chat:
    background: '{colors.surface-card}'
    foreground: '{colors.purple-ink}'
    radius: '{rounded.sm}'
  us-row:
    background: '{colors.surface-card}'
    radius: '{rounded.md}'
    selected-ring: '2px {colors.accent}'
    padding: '10px 12px'
  jira-status-badge:
    background: '{colors.blue-bg}'
    foreground: '{colors.blue-ink}'
    radius: '{rounded.xs}'
    typography: '{typography.jira-status}'
  pr-card:
    background: '{colors.surface-card}'
    radius: '{rounded.lg}'
    padding: '10px 14px'
    related-background: '{colors.surface-related}'
    related-ring: '1px inset #e1e1e8'
  draft-card:
    background: '{colors.surface-card}'
    radius: '{rounded.md}'
    padding: '10px 12px'
    body-clamp: 3
    stale-background: '{colors.stale-card-bg}'
    stale-ring: '1.5px {colors.stale-ring}'
  severity-pill:
    blocker: '{colors.red-ink} on {colors.red-bg}'
    major: '{colors.orange-ink} on {colors.orange-bg}'
    minor: '{colors.blue-ink} on {colors.blue-bg}'
    nit: '{colors.gray-ink} on {colors.gray-bg}'
    question: '{colors.purple-ink} on {colors.purple-bg}'
    radius: '{rounded.full}'
  path-line-chip:
    background: '{colors.mono-chip-bg}'
    foreground: '{colors.mono-chip-ink}'
    radius: '{rounded.xs}'
    typography: '{typography.mono}'
  skill-label:
    foreground: '{colors.purple-ink}'
    typography: '{typography.chip}'
  stale-note:
    background: '{colors.orange-bg}'
    foreground: '{colors.orange-ink-strong}'
    radius: 6px
  banner:
    background: '{colors.banner-bg}'
    border-bottom: '{colors.banner-border}'
  banner-error:
    background: '{colors.red-bg}'
    foreground: '{colors.red-ink}'
    border-bottom: '{colors.error-banner-border}'
  button-stop:
    background: '{colors.surface-card}'
    foreground: '{colors.red-ink}'
    border: '{colors.hairline}'
    radius: '{rounded.sm}'
    label: '■ Stop now'
  button-disabled:
    opacity: '{colors.disabled-opacity}'
  shortcut-keycap:
    background: '{colors.surface-card}'
    border: '{colors.hairline}'
    radius: '{rounded.xs}'
    typography: '{typography.mono}'
  empty-state-badge:
    background: '{colors.green-bg}'
    foreground: '{colors.green-ink}'
    size: 52px
    radius: '{rounded.full}'
---

## Brand & Style

US Review is a working surface, not a dashboard to admire. It lives inside DevHub, a native macOS SwiftUI app, and wears DevHub's existing clothes: soft white cards on a pale grey window, one blue accent, the grouped colour-icon sidebar, and monospace `path:line` chips borrowed from ai-step-notes. Nothing about it should look like a new product.

The posture is "drafts on the desk". Every comment the AI wrote waits as a card, and the only loud colours are the ones that tell Khanh what deserves his attention first: a red blocker, an orange stale or changed PR. Everything else stays quiet so the reading is easy at 9am.

Composition reference: [`mockups/directions-A.html`](mockups/directions-A.html), section **A · Two-pane** (hero window plus the Polling OFF / "Nothing left to approve" state window). The file still shows directions B and C for history; only A was chosen. Every other surface (Stop now, Proposals, STOPPED group, Health sheet, inline Edit/Drop, Missed list, error banners, 2-US and Related PR, Settings → Shortcuts, empty state) is in [`mockups/key-screens.html`](mockups/key-screens.html), signed off by Khanh on 2026-12-21. The spines (`DESIGN.md`, `EXPERIENCE.md`) win on any conflict with the mockups; known differences: the mockups predate muted #6e6e73 and the "🔒 Chatting in Warp" state (spine-only).

## Colors

Light only. This is a deliberate choice (Khanh's preference), not a gap: no dark tokens are defined or planned for this tab.

- **Window grey (`{colors.window-bg}` #f6f6f9)** is the canvas behind both panes. **Card white (`{colors.surface-card}` #ffffff)** is every US row, PR card and draft card. The header bar is white too, separated by a `{colors.hairline}` (#e4e4ea) rule.
- **Accent blue (`{colors.accent}` #0062cc)** is for primary buttons (Post, Review, Add to US, + Follow US, Turn on, Approve), the selected-US ring, "Show more" and the running spinner. It never colours a severity.
- **Ink** runs `{colors.ink-primary}` #1d1d1f (titles, body), `{colors.ink-secondary}` #555 (PR titles, draft body is #333), `{colors.ink-muted}` #6e6e73 (timestamps, "reviewed @ sha", helper text).
- **Semantic pairs** (ink on tint), always with a text label:
  - Red #b4232a / #fde5e6: blocker, "N blocker", "Missed while polling OFF", "N missed", Unfollow, Drop and "■ Stop now" text, error banner (Jira 401).
  - Orange #8f4d00 / #fff0dc: major, "New push since review", "⚠ Stale", "N changed", "⚠ PR belongs to 2 US", "Reopened", Health warning. The stale card adds a #f0c36d ring on #fffdf6 and a note in #7a4700.
  - Blue #0a5fd0 / #e6f0ff: minor, "N drafts" count, "Running…", Jira status badge.
  - Purple #6c4bd8 / #efe9ff: question, skill name, "Related · key only in body", the Chat in Warp button text.
  - Green #16703a / #e2f7e8: Healthy, "✎ Updated after chat", "0 drafts", the "Nothing left to approve" check.
  - Grey #666 / #eeeef2: nit, "Not reviewed", neutral counts.
- **Banner yellow (`{colors.banner-bg}` #fff8dc, border #ecd98a)** is reserved for tab-wide conditions (Polling OFF). Not for per-card states.
- **Sidebar** keeps DevHub's #e8e5e0 with the selected row in #2f6fed.

Contrast (WCAG, measured 2026-12-21 after darkening): body #1d1d1f on white 16.8:1; #555 on white 7.5:1; white on accent #0062cc **5.8:1** (was 4.0 on #0a7aff). Pill pairs (ink on its tint): red #b4232a **5.5:1** (was 4.0), orange #8f4d00 **5.8:1** (was 3.5), green #16703a **5.5:1** (was 3.9), blue #0a5fd0 5.1:1, purple #6c4bd8 4.9:1, grey #666 5.0:1 (these three already passed, unchanged); stale note #7a4700 on #fff0dc 6.9:1. The same inks on white (Drop, Stop now, Chat text buttons) are all ≥ 5.7:1. Muted #6e6e73 on white **5.1:1** (was 3.4 on #8a8a90), 4.7:1 on window grey #f6f6f9. Every pill, accent button and text colour now meets 4.5:1.

## Typography

System font (SF Pro) throughout; SF Mono for `path:line`, SHAs and code spans. Sizes follow the mock and match DevHub's existing tabs (todos-redesign: 11–16pt range).

| Role | Token | Use |
|---|---|---|
| Tab title | `{typography.tab-title}` | "US Review" in the header bar |
| US heading | `{typography.us-heading}` | Selected US key at the top of the right pane |
| Row title | `{typography.row-title}` | US key in a row, PR `repo#number` |
| Body | `{typography.body}` | Draft body (clamped to 3 lines), banner text |
| Meta | `{typography.meta}` | US name, PR title, timestamps, helper text |
| Chip | `{typography.chip}` | Severity pills, state chips, skill label |
| Group label | `{typography.group-label}` | "FOLLOWED 2", "PROPOSALS n" (uppercase) |
| Jira status | `{typography.jira-status}` | IN DEVELOPMENT badge (uppercase) |
| Mono | `{typography.mono}` | `path:line`, SHA, inline code |

## Layout & Spacing

Inside DevHub's window: DevHub sidebar (188pt, unchanged) → US Review main area. Main area = header bar on top, then two panes:

- **Left list**, fixed `{spacing.list-width}` (300pt), padding 10pt, background `{colors.window-bg}`, hairline on the right. US rows stack with 8pt gaps.
- **Right detail**, flexible, padding 12pt × `{spacing.pane-padding-x}`. One scrolling column: US header line, then Proposals (when any), then PR cards (8pt apart), drafts nested inside an expanded PR card and indented 23pt under the chevron.
- Banners sit between the header bar and the panes, full width.

Spacing scale is the mock's 4 / 6 / 8 / 10 / 12 / 14 / 16pt. Chips inside a row are 5–6pt apart; header bar items 8pt apart.

## Elevation & Depth

One elevation level, as in todos-redesign: cards use `0 1px 3px #0001` plus a 0.5pt #0001 outline. No stacked shadows, no shadow on hover. Selection is a 2pt accent ring, not a lift. The related PR card drops the shadow and uses a 1pt inset #e1e1e8 ring on #fbfbfd so it reads as "information, not work".

## Shapes

- `{rounded.lg}` 14pt: PR cards (matches todos soft cards).
- `{rounded.md}` 12pt: US rows, draft cards.
- `{rounded.sm}` 7pt: buttons, input fields.
- `{rounded.xs}` 4pt: `path:line` chip, Jira status badge.
- `{rounded.full}`: severity pills, state chips, Health chip, polling switch.

## Components

- **Header bar** — "US Review" title · polling switch with label "Polling ON/OFF" · "■ Stop now (n)" (`{components.button-stop}`, only while runs are active) · muted "Last poll 2 min ago" · Health chip · spacer · "🔗 Paste PR link…" field (≈250pt) · "OMPBLINK-…" field (≈150pt) · primary "+ Follow US".
- **Polling switch** — 30×18pt pill, `{colors.switch-on}` when ON, `{colors.switch-off}` when OFF, white knob.
- **Health chip** — pill with a dot: "● Healthy" green, "● N warning(s)" orange.
- **US row** — white card: key (row-title, bold) + Jira status badge right-aligned; US name in meta; a wrap row of count chips (`N PRs` grey, `N drafts` blue, `N blocker` red, `N changed` orange, `N missed` red, `0 drafts` green). Selected = 2pt accent ring.
- **Stopped group (left list)** — collapsible group-label "STOPPED n" at the bottom of the left list, under FOLLOWED; rows are muted (no shadow, #fbfbfd, grey ink) with "Unfollowed" or "Auto-stopped · DEVELOPED" as meta.
- **Reopened banner (on a stopped US row)** — orange-tint strip inside the row: "Reopened → Follow again?" with primary-small "Follow again" and secondary-small "Dismiss" (key-screens §3).
- **US header (right pane)** — key in us-heading, Jira badge, muted "· synced 2 min ago", spacer, secondary "↻ Sync PRs", primary "Review all new (n)", destructive-text "Unfollow".
- **Proposals section** — group-label "PROPOSALS n" above the PR cards, then compact white cards: a target chip (e.g. "dossier · AC 3"), the proposal text, the source (run + PR) in muted, and small "Approve" (primary) / "Reject" (secondary) buttons (key-screens §2).
- **PR card** — chevron (› collapsed, ⌄ expanded) · `repo#number` (row-title) · PR title (meta, single line, ellipsis) · spacer · one state chip · muted meta (e.g. "reviewed @ a1c9e2f", "started 1 min ago", "1 draft · 3 new commits") · optional small button (Review / Recheck / Add to US / ■ Stop). Drafts area has a #f0f0f4 top rule.
- **State chips (PR)** — "N drafts · N blocker" (red if any blocker, else blue), "⟳ Running… <skill>" (blue with spinner), "New push since review" (orange), "Not reviewed" (grey), "Missed while polling OFF" (red), "👀 Cần bạn tự review" (orange; no review skill routes the head), "Related · key only in body" (purple), "⚠ PR belongs to 2 US" (orange, extra chip; its help text names both US), "🔒 Chatting in Warp" (purple; spine-only, not mocked: replaces the card's buttons and every draft action on that PR is disabled until the Warp session exits).
- **Draft card** — header row: severity pill · `path:line` mono chip · skill label (purple) · optional "⚠ Stale" (orange) / "✎ Updated after chat" (green) chips. Body in `{typography.body}` (Vietnamese copy by default, "Xem bản EN"/"Xem bản VI" accent link to switch; grey "Chưa có bản VI" pill when there is none), clamped to 3 lines, "Xem thêm" link in accent below. Shipped chip text is Vietnamese ("⚠ Đã cũ", "✎ Đã cập nhật sau chat", "🔒 Đang chat trong Warp", "N draft", "N có push mới"); the English names here describe the role. Action row of small buttons: Post (primary) · Pending · ⌘ Chat in Warp (purple text) · Edit · Drop (red text).
- **Stale draft card** — `{colors.stale-card-bg}` with a 1.5pt `{colors.stale-ring}`, plus a stale note box ("Line 58 changed in a new push (a1c9e2f → 7f03b6d). Re-check before posting."). Action row: Recheck (primary) · Post and Pending shown disabled (`{components.button-disabled}`, help text "Stale: recheck first") · ⌘ Chat in Warp · Drop. Edit is hidden.
- **Inline edit / drop reason** — Edit turns the body into a multi-line native text editor (field-bg, 2pt accent focus ring) inside the same card with Save (primary) / Cancel. Drop reveals a labelled single-line "Reason (required)" field with "Drop" (red text) disabled until non-empty, plus Cancel (key-screens §5).
- **Banner** — full-width yellow strip: icon "⏸", bold lead sentence, detail, spacer, primary-small action ("Turn on").
- **Error banner** — same slot, `{components.banner-error}`: "Jira returned 401. Check Jira credentials, then Retry." + Retry. Never shows tokens, emails or headers.
- **Empty state** — centred 52pt green circle with ✓, bold 15pt "Nothing left to approve", meta line under it.
- **Health sheet** — native macOS sheet (≈560pt wide) with three white cards: Failed runs (PR, skill, error first line, time, Retry), Stuck runs (PR, skill, running for, ■ Stop), Edit/drop rate per skill (skill, drafts, edited %, dropped %, top drop reason). No run counts per day (key-screens §4).
- **Missed list** — group-label "MISSED WHILE OFF n" at the top of the US detail, only after Polling turns ON or after Sync PRs; each PR card carries "Missed while polling OFF" + Recheck (key-screens §6).
- **Shortcut keycap** — mono key in a small hairline box (e.g. `P`), shown in Settings → Shortcuts and in button help tooltips.
- **Chat lock** — spine-only (no mockup). PR card shows a purple "🔒 Chatting in Warp" chip plus a small destructive "■ End chat" button (runs `us chat-end <prId>`, stops the Warp chat and unlocks at once) in place of its state chip's action button; its draft action rows render disabled (`{components.button-disabled}`) with help text "Locked while chatting in Warp".
- **Sidebar entry** — "US Review" in DevHub's WORK group with a count badge (mock shows 7).

## Do's and Don'ts

| Do | Don't |
|---|---|
| Put a text label on every coloured chip | Use colour alone for severity or PR state |
| Keep red for blocker, missed and destructive text | Use red for Health warnings (orange) |
| Clamp draft bodies to 3 lines with "Show more" | Truncate a draft without a way to read it fully |
| Show `path:line` in the mono chip, never wrapped | Hide the line reference inside the body |
| One elevation level, selection by accent ring | Lift cards on hover or nest shadows |
| Reuse DevHub tokens from todos / sidebar / ai-step-notes | Introduce a new accent or font for this tab |
| Keep the yellow banner for tab-wide conditions | Use the banner for per-PR or per-draft messages |
| Show disabled Post / Pending on a stale draft | Hide them, so the card layout jumps |
| Use the darkened inks (≥ 4.5:1) for every pill | Reintroduce #0a7aff / #d92d33 / #c46a00 / #1c8a3d for text |
