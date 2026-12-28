import SwiftUI
import AppKit

// Pure helpers behind the view (keyboard routing, draft selection, review targets); tested in Tests/main.swift.
enum USReviewNav {
    /// Normalises a keyDown to the key names `Combo` stores ("↓", "↑", lowercase letters).
    static func eventKey(keyCode: UInt16, chars: String?) -> String? {
        switch keyCode {
        case 125: return "↓"
        case 126: return "↑"
        default: return chars?.lowercased().first.map(String.init)
        }
    }

    /// The `usreview.*` action bound to this key + modifiers, if any. Other ids are never routed here.
    static func actionId(key: String, mods: NSEvent.ModifierFlags, map: [String: Combo]) -> String? {
        let m = mods.intersection(Combo.mask)
        return map.first { $0.key.hasPrefix("usreview.") && $0.value.key == key && $0.value.flags == m }?.key
    }

    static func shouldRoute(tabSelected: Bool, textEditing: Bool, modalOpen: Bool) -> Bool {
        tabSelected && !textEditing && !modalOpen
    }

    /// Next/previous id, clamped at the ends. No (or a vanished) selection starts at the end matching the direction.
    static func step(_ ids: [Int64], from current: Int64?, by delta: Int) -> Int64? {
        guard !ids.isEmpty else { return nil }
        guard let current, let i = ids.firstIndex(of: current) else { return delta < 0 ? ids.last : ids.first }
        return ids[min(max(i + delta, 0), ids.count - 1)]
    }

    /// The Vietnamese copy to show by default; nil when the engine has none (v1 db, or cleared by an edit).
    static func viBody(_ d: DraftRow) -> String? {
        guard let v = d.bodyVi, !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return v
    }

    static func canDrop(_ reason: String) -> Bool { !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Save (edit) / Drop of an already-open area: needs text, and the action must still be allowed (not stale for edit).
    static func canSubmit(_ a: DraftAction, _ d: DraftRow, text: String) -> Bool {
        canDrop(text) && USReviewLogic.draftActions(d).contains(a)
    }

    /// Confirmation text for "Post tất cả": open drafts are posted as one review; pending ones ride along; stale ones are skipped.
    static func postAllPrompt(_ drafts: [DraftRow], label: String) -> String {
        let open = drafts.filter { $0.status == "open" }
        let blockers = open.filter { $0.severity == "blocker" }.count
        let pending = drafts.filter { $0.status == "pending" }.count
        var s = "Post \(open.count) draft" + (blockers > 0 ? " (\(blockers) blocker)" : "") + " lên \(label) thành 1 GitHub review?"
        if pending > 0 { s += " Kèm \(pending) comment đang pending." }
        if drafts.contains(where: { $0.status == "stale" }) { s += " Draft đã cũ được check lại, còn cũ thì bỏ qua." }
        return s
    }

    /// Drafts still waiting for a decision; posted/pending/dropped ones leave the list.
    static func visibleDrafts(_ drafts: [DraftRow]) -> [DraftRow] { drafts.filter { $0.status == "open" || $0.status == "stale" } }

    static func isActive(_ runs: [RunRow]) -> Bool { runs.contains { $0.status == "running" || $0.status == "queued" } }

    /// "Review all new": never reviewed or new push since review. Related, running, chatting (per-PR button still works), missed (they use Recheck) and manual-review PRs are excluded.
    static func reviewAllTargets(_ prs: [PRRow], runsByPR: [Int64: [RunRow]]) -> [PRRow] {
        prs.filter { $0.link != "related" && $0.chatSession == nil && $0.missedAt == nil && $0.manualReviewSha != $0.headSha && $0.reviewedSha != $0.headSha && !isActive(runsByPR[$0.id] ?? []) }
    }
}

// DESIGN.md tokens (light only).
enum UST {
    static func hex(_ v: UInt32) -> Color {
        Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
    static let window = hex(0xf6f6f9), card = Color.white, related = hex(0xfbfbfd), hairline = hex(0xe4e4ea), inner = hex(0xf0f0f4)
    static let field = hex(0xeeeef2), ink = hex(0x1d1d1f), ink2 = hex(0x555555), body = hex(0x333333), muted = hex(0x6e6e73), accent = hex(0x0062cc)
    static let monoBg = hex(0xf3f1ed), monoInk = hex(0x333333)
    static let red = hex(0xb4232a), redBg = hex(0xfde5e6), orange = hex(0x8f4d00), orangeBg = hex(0xfff0dc), orangeStrong = hex(0x7a4700)
    static let staleRing = hex(0xf0c36d), staleBg = hex(0xfffdf6), blue = hex(0x0a5fd0), blueBg = hex(0xe6f0ff)
    static let purple = hex(0x6c4bd8), purpleBg = hex(0xefe9ff), green = hex(0x16703a), greenBg = hex(0xe2f7e8), gray = hex(0x666666), grayBg = hex(0xeeeef2)
    static let switchOn = hex(0x34c759), bannerBg = hex(0xfff8dc), bannerBorder = hex(0xecd98a), errorBorder = hex(0xf3c2c4), relatedRing = hex(0xe1e1e8)
}

struct USPill: View {
    let text: String, ink: Color, bg: Color
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(ink).lineLimit(1)
            .padding(.horizontal, 7).padding(.vertical, 2).background(bg, in: Capsule())
    }
}

struct USButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, destructive, chat }
    var kind: Kind = .secondary

    func makeBody(configuration: Configuration) -> some View { Label(kind: kind, configuration: configuration) }

    private struct Label: View {
        let kind: Kind
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            let fg: Color = kind == .primary ? .white : kind == .destructive ? UST.red : kind == .chat ? UST.purple : UST.ink
            configuration.label.font(.system(size: 12, weight: .medium)).foregroundStyle(fg)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(kind == .primary ? UST.accent : UST.card, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(kind == .primary ? Color.clear : UST.hairline))
                .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
                .contentShape(Rectangle())
        }
    }
}

/// Lays chips left to right and wraps them onto new lines (US row count chips).
struct USFlow: Layout {
    var spacing: CGFloat = 5
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal.width ?? .infinity, subviews)
        return CGSize(width: rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(bounds.width, subviews) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }
    private func arrange(_ maxWidth: CGFloat, _ subviews: Subviews) -> [(items: [Int], y: CGFloat, width: CGFloat, height: CGFloat)] {
        var rows: [(items: [Int], y: CGFloat, width: CGFloat, height: CGFloat)] = []
        var cur: (items: [Int], y: CGFloat, width: CGFloat, height: CGFloat) = ([], 0, 0, 0)
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            if !cur.items.isEmpty && cur.width + spacing + size.width > maxWidth {
                rows.append(cur)
                cur = ([], cur.y + cur.height + spacing, 0, 0)
            }
            cur.width += (cur.items.isEmpty ? 0 : spacing) + size.width
            cur.height = max(cur.height, size.height)
            cur.items.append(i)
        }
        if !cur.items.isEmpty { rows.append(cur) }
        return rows
    }
}

private struct PendingLink: Identifiable { let url: String; var id: String { url } }

struct USReviewView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject private var store: USReviewStore
    @ObservedObject private var shortcuts = ShortcutStore.shared

    @State private var selectedUS: String?
    @State private var expanded: Set<Int64> = []
    @State private var selectedDraft: Int64?
    @State private var busy: Set<String> = []
    @State private var errors: [String: String] = [:]
    @State private var followKey = ""
    @State private var pasteURL = ""
    @State private var showHealth = false
    @State private var pendingLink: PendingLink?
    @State private var showStopped = true
    @State private var editing: [Int64: String] = [:]
    @State private var dropping: [Int64: String] = [:]
    @State private var showMore: Set<Int64> = []
    @State private var showEN: Set<Int64> = []
    @State private var fullHeight: [Int64: CGFloat] = [:]
    @State private var clampedHeight: [Int64: CGFloat] = [:]
    @State private var syncedAt: [String: Date] = [:]
    @State private var monitor: Any?
    @State private var confirmPostAll: Int64?
    @FocusState private var focus: Field?

    private enum Field: Hashable { case follow, paste, edit(Int64), drop(Int64) }

    private var snap: USSnapshot { store.snapshot }
    private var currentUS: USRow? {
        let active = store.groups.active
        return active.first { $0.key == selectedUS } ?? active.first
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            banners
            if store.engineInstalled {
                HStack(spacing: 0) {
                    leftPane.frame(width: 300)
                    Rectangle().fill(UST.hairline).frame(width: 1)
                    rightPane.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                VStack(spacing: 6) {
                    Text("Không tìm thấy engine US Review").font(.system(size: 15, weight: .bold)).foregroundStyle(UST.ink)
                    Text(USReviewStore.emptyMessage).font(.system(size: 12)).foregroundStyle(UST.muted)
                    Text(USReviewStore.defaultPath).font(.system(size: 11, design: .monospaced)).foregroundStyle(UST.muted).textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(UST.window)
        .environment(\.colorScheme, .light)
        .sheet(isPresented: $showHealth) { healthSheet }
        .sheet(item: $pendingLink) { linkPicker($0) }
        .onAppear { installKeys(); openTarget() }
        .onDisappear(perform: removeKeys)
        .onChange(of: app.openUSReview) { _, _ in openTarget() }
        .onChange(of: store.snapshot.prsByUS) { _, _ in openTarget() }
    }

    // A notification tap selects the US and expands the PR. If the PR is not loaded yet, the target stays until the next snapshot.
    private func openTarget() {
        guard let t = app.openUSReview else { return }
        let keys = t.us.map { [$0] } ?? store.groups.active.map(\.key)
        for k in keys {
            if let pr = snap.prsByUS[k]?.first(where: { USReviewLogic.prLabel($0) == t.pr }) {
                selectedUS = k
                selectedDraft = nil
                expanded.insert(pr.id)
                app.openUSReview = nil
                return
            }
        }
    }

    // MARK: header + banners

    private var activeRuns: Int { snap.runsByPR.values.reduce(0) { $0 + $1.filter { $0.status == "running" || $0.status == "queued" }.count } }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Text("US Review").font(.system(size: 15, weight: .bold)).foregroundStyle(UST.ink)
            Toggle(isOn: Binding(get: { snap.pollingOn }, set: { on in perform("polling", [.polling(on: on)]) })) {
                Text(snap.pollingOn ? "Polling ON" : "Polling OFF").font(.system(size: 12, weight: .medium)).foregroundStyle(UST.ink)
            }
            .toggleStyle(.switch).controlSize(.mini).tint(UST.switchOn)
            .disabled(!store.engineInstalled || busy.contains("polling"))
            .accessibilityLabel("Polling")
            if activeRuns > 0 {
                Button("■ Dừng ngay (\(activeRuns))") { perform("stopAll", [.stopRuns(pr: nil)]) }
                    .buttonStyle(USButtonStyle(kind: .destructive)).disabled(busy.contains("stopAll"))
                    .accessibilityLabel("Dừng tất cả \(activeRuns) run đang chạy")
            }
            if let t = snap.lastTick {
                Text("Lần poll cuối \(relative(t.at))").font(.system(size: 12)).foregroundStyle(UST.muted)
            }
            Button { showHealth = true } label: { healthChip }
                .buttonStyle(.plain).disabled(!store.engineInstalled).accessibilityLabel("Mở tình trạng run")
            Spacer()
        }
        .padding(.vertical, 9).padding(.horizontal, 14)
        .background(UST.card)
        .overlay(alignment: .bottom) { Rectangle().fill(UST.hairline).frame(height: 1) }
    }

    @ViewBuilder private var healthChip: some View {
        if let h = store.health {
            if h.warnings == 0 { USPill(text: "● Ổn định", ink: UST.green, bg: UST.greenBg) }
            else { USPill(text: "● \(h.warnings) cảnh báo", ink: UST.orange, bg: UST.orangeBg) }
        } else {
            USPill(text: "● Tình trạng", ink: UST.gray, bg: UST.grayBg)
        }
    }

    @ViewBuilder private var banners: some View {
        if let e = store.lastError {
            banner("Không đọc được database US Review: \(e)", error: true)
        }
        if store.engineInstalled && !snap.pollingOn {
            HStack(spacing: 8) {
                Text("⏸").accessibilityHidden(true)
                Text("\(Text("Polling đang OFF.").bold()) Push và PR mới sẽ không được nhận.").font(.system(size: 12.5))
                Spacer()
                Button("Bật") { perform("polling", [.polling(on: true)]) }
                    .buttonStyle(USButtonStyle(kind: .primary)).disabled(busy.contains("polling"))
            }
            .foregroundStyle(UST.ink).padding(.vertical, 7).padding(.horizontal, 14)
            .background(UST.bannerBg).overlay(alignment: .bottom) { Rectangle().fill(UST.bannerBorder).frame(height: 1) }
        }
        if let t = snap.lastTick, t.outcome == "error", snap.pollingOn {
            banner("Lần poll cuối bị lỗi: \(t.error ?? "lỗi không rõ"). Sẽ thử lại ở lần poll sau.", error: true)
        }
        ForEach(["polling", "stopAll"], id: \.self) { k in
            if let e = errors[k] { banner(e, error: true) { errors[k] = nil } }
        }
    }

    private func banner(_ text: String, error: Bool, onClose: (() -> Void)? = nil) -> some View {
        HStack(spacing: 8) {
            Text(text).font(.system(size: 12.5)).foregroundStyle(error ? UST.red : UST.ink).lineLimit(2)
            Spacer()
            if let onClose {
                Button(action: onClose) { Image(systemName: "xmark") }.buttonStyle(.borderless).accessibilityLabel("Đóng thông báo")
            }
        }
        .padding(.vertical, 7).padding(.horizontal, 14)
        .background(error ? UST.redBg : UST.bannerBg)
        .overlay(alignment: .bottom) { Rectangle().fill(error ? UST.errorBorder : UST.bannerBorder).frame(height: 1) }
    }

    // MARK: left pane

    private var leftPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                inputField("OMPBLINK-…", text: $followKey, field: .follow, onSubmit: follow)
                Button("+ Theo dõi US", action: follow).buttonStyle(USButtonStyle(kind: .primary))
                    .disabled(followKey.trimmingCharacters(in: .whitespaces).isEmpty || busy.contains("follow"))
            }
            errorLine("follow")
            HStack(spacing: 6) {
                inputField("🔗 Dán link PR…", text: $pasteURL, field: .paste, onSubmit: pasteLink)
                Button("Mở", action: pasteLink).buttonStyle(USButtonStyle())
                    .disabled(pasteURL.trimmingCharacters(in: .whitespaces).isEmpty || busy.contains("paste"))
            }
            errorLine("paste")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    let g = store.groups
                    groupLabel("ĐANG THEO DÕI \(g.active.count)")
                    if g.active.isEmpty {
                        Text("Nhập Jira key ở trên để theo dõi một US.").font(.system(size: 12)).foregroundStyle(UST.muted)
                    }
                    ForEach(g.active) { usRow($0) }
                    if !g.stopped.isEmpty {
                        Button { showStopped.toggle() } label: {
                            HStack(spacing: 4) {
                                Image(systemName: showStopped ? "chevron.down" : "chevron.right").font(.system(size: 10, weight: .bold))
                                groupLabel("ĐÃ DỪNG \(g.stopped.count)")
                            }
                            .foregroundStyle(UST.muted).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).padding(.top, 6)
                        .accessibilityLabel("US đã dừng, \(g.stopped.count)").accessibilityValue(showStopped ? "đang mở rộng" : "đang thu gọn")
                        if showStopped { ForEach(g.stopped) { stoppedRow($0) } }
                    }
                }
                .padding(2)
            }
        }
        .padding(10)
        .background(UST.window)
    }

    private func inputField(_ prompt: String, text: Binding<String>, field: Field, onSubmit: @escaping () -> Void) -> some View {
        TextField(prompt, text: text).textFieldStyle(.plain).font(.system(size: 12))
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(UST.field, in: RoundedRectangle(cornerRadius: 7))
            .focused($focus, equals: field).onSubmit(onSubmit)
    }

    private func groupLabel(_ s: String) -> some View {
        Text(s).font(.system(size: 11.5, weight: .bold)).tracking(0.35).foregroundStyle(UST.muted)
    }

    private func jiraBadge(_ status: String) -> some View {
        Text(status.uppercased()).font(.system(size: 10, weight: .bold)).tracking(0.4).foregroundStyle(UST.blue).lineLimit(1)
            .padding(.horizontal, 5).padding(.vertical, 2).background(UST.blueBg, in: RoundedRectangle(cornerRadius: 4))
            .opacity(status.isEmpty ? 0 : 1)
    }

    private func mainPRs(_ key: String) -> [PRRow] { (snap.prsByUS[key] ?? []).filter { $0.link != "related" } }

    private func usRow(_ us: USRow) -> some View {
        let prs = mainPRs(us.key)
        let open = prs.flatMap { snap.draftsByPR[$0.id] ?? [] }.filter { $0.status == "open" }
        let blockers = open.filter { $0.severity == "blocker" }.count
        let changed = prs.filter { $0.reviewedSha != nil && $0.reviewedSha != $0.headSha }.count
        let missed = prs.filter { $0.missedAt != nil }.count
        let selected = currentUS?.key == us.key
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(us.key).font(.system(size: 13, weight: .semibold)).foregroundStyle(UST.ink)
                Spacer()
                jiraBadge(us.jiraStatus)
            }
            if !us.title.isEmpty { Text(us.title).font(.system(size: 12)).foregroundStyle(UST.ink2).lineLimit(2) }
            USFlow(spacing: 5) {
                USPill(text: "\(prs.count) PR", ink: UST.gray, bg: UST.grayBg)
                if !open.isEmpty { USPill(text: "\(open.count) draft", ink: UST.blue, bg: UST.blueBg) }
                else if !prs.isEmpty { USPill(text: "0 draft", ink: UST.green, bg: UST.greenBg) }
                if blockers > 0 { USPill(text: "\(blockers) blocker", ink: UST.red, bg: UST.redBg) }
                if changed > 0 { USPill(text: "\(changed) có push mới", ink: UST.orange, bg: UST.orangeBg) }
                if missed > 0 { USPill(text: "\(missed) bị lỡ", ink: UST.red, bg: UST.redBg) }
            }
        }
        .padding(.vertical, 10).padding(.horizontal, 12)
        .background(UST.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? UST.accent : Color.black.opacity(0.06), lineWidth: selected ? 2 : 0.5))
        .shadow(color: .black.opacity(0.06), radius: 1.5, y: 1)
        .contentShape(Rectangle())
        .onTapGesture { selectedUS = us.key; selectedDraft = nil }
        .accessibilityElement(children: .combine).accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func stoppedRow(_ us: USRow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(us.key).font(.system(size: 13, weight: .semibold)).foregroundStyle(UST.ink2)
                Spacer()
                jiraBadge(us.jiraStatus)
            }
            if !us.title.isEmpty { Text(us.title).font(.system(size: 12)).foregroundStyle(UST.muted).lineLimit(1) }
            Text(us.state == "auto-stopped" ? "Tự dừng · \(us.jiraStatus)" : "Đã bỏ theo dõi").font(.system(size: 12)).foregroundStyle(UST.muted)
            if us.reopenedAt != nil && us.dismissedAt == nil {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Đã mở lại → Theo dõi lại?").font(.system(size: 12, weight: .semibold)).foregroundStyle(UST.orangeStrong)
                    HStack(spacing: 6) {
                    Button("Theo dõi lại") { perform("us-\(us.key)", [.follow(key: us.key)]) { selectedUS = us.key } }
                        .buttonStyle(USButtonStyle(kind: .primary))
                    Button("Bỏ qua") { perform("us-\(us.key)", [.dismissReopen(key: us.key)]) }.buttonStyle(USButtonStyle())
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .disabled(busy.contains("us-\(us.key)"))
                .padding(6).background(UST.orangeBg, in: RoundedRectangle(cornerRadius: 6))
            }
            errorLine("us-\(us.key)")
        }
        .padding(.vertical, 10).padding(.horizontal, 12)
        .background(UST.related, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(UST.relatedRing, lineWidth: 1))
    }

    // MARK: right pane

    @ViewBuilder private var rightPane: some View {
        if let us = currentUS {
            ScrollViewReader { proxy in
                ScrollView {
                    usDetail(us).padding(.vertical, 12).padding(.horizontal, 16)
                }
                .onChange(of: selectedDraft) { _, id in
                    if let id { withAnimation { proxy.scrollTo("draft-\(id)", anchor: .center) } }
                }
            }
        } else {
            Text("Theo dõi một US bằng Jira key để bắt đầu.").font(.system(size: 12)).foregroundStyle(UST.muted)
        }
    }

    private func usDetail(_ us: USRow) -> some View {
        let all = snap.prsByUS[us.key] ?? []
        let missed = all.filter { $0.link != "related" && $0.missedAt != nil }
        let main = all.filter { $0.link != "related" && $0.missedAt == nil }
        let related = all.filter { $0.link == "related" }
        let waiting = (missed + main).flatMap { USReviewNav.visibleDrafts(snap.draftsByPR[$0.id] ?? []) }
        return VStack(alignment: .leading, spacing: 8) {
            usHeader(us, prs: missed + main)
            proposals(us.key)
            if !missed.isEmpty {
                groupLabel("BỊ LỠ KHI OFF \(missed.count)").padding(.top, 4)
                ForEach(missed) { prCard($0, us: us) }
            }
            if !main.isEmpty && !missed.isEmpty { groupLabel("PR \(main.count)").padding(.top, 4) }
            ForEach(main) { prCard($0, us: us) }
            if all.isEmpty {
                Text("Chưa có PR. Bấm ↻ Sync PR để liệt kê các PR đang mở của \(us.key).").font(.system(size: 12)).foregroundStyle(UST.muted)
            } else if waiting.isEmpty && !(missed + main).isEmpty {
                nothingLeft(us.key)
            }
            if !related.isEmpty {
                groupLabel("PR LIÊN QUAN \(related.count)").padding(.top, 4)
                ForEach(related) { relatedCard($0, us: us) }
            }
        }
    }

    private func usHeader(_ us: USRow, prs: [PRRow]) -> some View {
        let targets = USReviewNav.reviewAllTargets(prs, runsByPR: snap.runsByPR)
        let syncing = busy.contains("sync-\(us.key)")
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(us.key).font(.system(size: 17, weight: .bold)).foregroundStyle(UST.ink)
                jiraBadge(us.jiraStatus)
                if let at = syncedAt[us.key] { Text("· đã sync \(relative(at.timeIntervalSince1970))").font(.system(size: 12)).foregroundStyle(UST.muted) }
                Spacer()
                Button { perform("sync-\(us.key)", [.sync(key: us.key)]) { syncedAt[us.key] = Date() } } label: {
                    HStack(spacing: 4) {
                        if syncing { ProgressView().controlSize(.mini) }
                        Text("↻ Sync PR")
                    }
                }
                .buttonStyle(USButtonStyle()).disabled(syncing)
                Button("Review tất cả PR mới (\(targets.count))") {
                    perform("us-\(us.key)", targets.map { .review(target: $0.url, usKey: us.key) })
                }
                .buttonStyle(USButtonStyle(kind: .primary)).disabled(targets.isEmpty || busy.contains("us-\(us.key)"))
                Button("Bỏ theo dõi") { perform("us-\(us.key)", [.unfollow(key: us.key)]) }
                    .buttonStyle(USButtonStyle(kind: .destructive)).disabled(busy.contains("us-\(us.key)"))
            }
            if !us.title.isEmpty { Text(us.title).font(.system(size: 12)).foregroundStyle(UST.ink2) }
            errorLine("sync-\(us.key)")
            errorLine("us-\(us.key)")
        }
    }

    @ViewBuilder private func proposals(_ key: String) -> some View {
        let items = snap.proposalsByUS[key] ?? []
        if !items.isEmpty {
            groupLabel("ĐỀ XUẤT \(items.count)").padding(.top, 4)
            ForEach(items) { p in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top, spacing: 8) {
                        USPill(text: "dossier · \(p.section)", ink: UST.gray, bg: UST.grayBg)
                        Text(p.text).font(.system(size: 12.5)).foregroundStyle(UST.body).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        Spacer(minLength: 6)
                        Button("Duyệt") { perform("prop-\(p.id)", [.approve(proposalId: p.id)]) }.buttonStyle(USButtonStyle(kind: .primary))
                        Button("Từ chối") { perform("prop-\(p.id)", [.reject(proposalId: p.id)]) }.buttonStyle(USButtonStyle())
                    }
                    .disabled(busy.contains("prop-\(p.id)"))
                    errorLine("prop-\(p.id)")
                }
                .padding(.vertical, 8).padding(.horizontal, 12)
                .background(UST.card, in: RoundedRectangle(cornerRadius: 12))
                .shadow(color: .black.opacity(0.06), radius: 1.5, y: 1)
            }
        }
    }

    private func nothingLeft(_ key: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark").font(.system(size: 22, weight: .bold)).foregroundStyle(UST.green)
                .frame(width: 52, height: 52).background(UST.greenBg, in: Circle())
            Text("Không còn gì cần duyệt").font(.system(size: 15, weight: .bold)).foregroundStyle(UST.ink)
            Text("Mọi draft của \(key) đã được post hoặc bỏ.").font(.system(size: 12)).foregroundStyle(UST.muted)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 24)
    }

    // MARK: PR cards

    private func repoName(_ pr: PRRow) -> String { "\(pr.repo.split(separator: "/").last.map(String.init) ?? pr.repo)#\(pr.number)" }

    private func otherUS(_ pr: PRRow) -> [String] {
        store.groups.active.map(\.key).filter { k in snap.prsByUS[k]?.contains { $0.id == pr.id && $0.link != "related" } == true }
    }

    private func prCard(_ pr: PRRow, us: USRow) -> some View {
        let isOpen = expanded.contains(pr.id)
        let drafts = USReviewNav.visibleDrafts(snap.draftsByPR[pr.id] ?? [])
        let owners = otherUS(pr)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: isOpen ? "chevron.down" : "chevron.right").font(.system(size: 11, weight: .bold))
                    .foregroundStyle(UST.muted).frame(width: 15)
                Text(repoName(pr)).font(.system(size: 13, weight: .semibold)).foregroundStyle(UST.ink).fixedSize()
                Text(pr.title).font(.system(size: 12)).foregroundStyle(UST.ink2).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 6)
                if owners.count > 1 {
                    USPill(text: "⚠ PR thuộc \(owners.count) US", ink: UST.orange, bg: UST.orangeBg).help(owners.joined(separator: ", "))
                }
                prState(pr, us: us, drafts: drafts)
            }
            .contentShape(Rectangle())
            .onTapGesture { toggle(pr.id) }
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: isOpen ? "Thu gọn" : "Mở rộng") { toggle(pr.id) }
            errorLine("pr-\(pr.id)").padding(.leading, 23)
            if isOpen {
                Rectangle().fill(UST.inner).frame(height: 1).padding(.top, 8)
                VStack(alignment: .leading, spacing: 8) {
                    if drafts.isEmpty { Text("Không có draft nào đang chờ.").font(.system(size: 12)).foregroundStyle(UST.muted) }
                    ForEach(drafts) { draftCard($0, pr: pr) }
                }
                .padding(.leading, 23).padding(.top, 8)
            }
        }
        .padding(.vertical, 10).padding(.horizontal, 14)
        .background(UST.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.black.opacity(0.06), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.06), radius: 1.5, y: 1)
        .id("pr-\(pr.id)")
    }

    private func toggle(_ id: Int64) {
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
    }

    /// One state chip + muted meta + the card's action button. The chat lock replaces the button.
    @ViewBuilder private func prState(_ pr: PRRow, us: USRow, drafts: [DraftRow]) -> some View {
        let runs = snap.runsByPR[pr.id] ?? []
        let unlocked: PRRow = { var p = pr; p.chatSession = nil; return p }()
        let badge = USReviewLogic.prBadge(unlocked, runs: runs, drafts: snap.draftsByPR[pr.id] ?? [])
        let chatting = pr.chatSession != nil
        let key = "pr-\(pr.id)"
        let stale = drafts.filter { $0.status == "stale" }.count
        switch badge {
        case .running:
            let run = runs.first { $0.status == "running" || $0.status == "queued" }
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini).tint(UST.accent)
                Text(run?.status == "queued" ? "Đang chờ…" : "Đang chạy…").font(.system(size: 11, weight: .semibold)).foregroundStyle(UST.blue)
            }
            .padding(.horizontal, 7).padding(.vertical, 2).background(UST.blueBg, in: Capsule())
            .accessibilityElement(children: .combine).accessibilityValue("Đang review")
            if let r = run { meta("bắt đầu \(relative(r.startedAt ?? r.queuedAt))") }
            if chatting { chatChip(pr) }
            if run?.status == "running" {
                Button("■ Dừng") { perform(key, [.stopRuns(pr: "\(pr.repo)#\(pr.number)")]) }
                    .buttonStyle(USButtonStyle(kind: .destructive)).disabled(busy.contains(key))
                    .accessibilityLabel("Dừng run review của \(repoName(pr))")
            }
        case .missed:
            USPill(text: "Bị lỡ khi polling OFF", ink: UST.red, bg: UST.redBg)
            primary("Recheck", key, pr: pr) { perform(key, [.recheck(target: pr.url)]) }
        case .manualReview:
            USPill(text: "👀 Cần bạn tự review", ink: UST.orange, bg: UST.orangeBg)
                .help("Không có skill AI cho loại file trong PR này, bạn tự review trên GitHub")
            if let u = URL(string: pr.url) {
                Button("Mở PR") { NSWorkspace.shared.open(u) }.buttonStyle(USButtonStyle(kind: .secondary))
                    .accessibilityLabel("Mở \(repoName(pr)) trên GitHub")
            }
            primary("Đã review xong", key, pr: pr) { perform(key, [.markReviewed(prId: pr.id)]) }
        case .needsAction(let n):
            let blockers = drafts.filter { $0.status == "open" && $0.severity == "blocker" }.count
            USPill(text: "\(n) draft" + (blockers > 0 ? " · \(blockers) blocker" : ""),
                   ink: blockers > 0 ? UST.red : UST.blue, bg: blockers > 0 ? UST.redBg : UST.blueBg)
            if let sha = pr.reviewedSha { meta("reviewed @ \(sha.prefix(7))") }
            if chatting { chatChip(pr) }
            postAllButton(pr, drafts: snap.draftsByPR[pr.id] ?? [], count: n)
            refreshButton(pr, kind: .secondary)
        case .reviewed, .chatting:
            if stale > 0 { USPill(text: "\(stale) đã cũ", ink: UST.orange, bg: UST.orangeBg) }
            else { USPill(text: "0 draft", ink: UST.green, bg: UST.greenBg) }
            if let sha = pr.reviewedSha { meta("reviewed @ \(sha.prefix(7))") }
            if stale > 0 {
                refreshButton(pr, kind: .primary)
                Button("Recheck bằng AI") { perform(key, [.recheck(target: pr.url)]) }
                    .buttonStyle(USButtonStyle(kind: .secondary)).disabled(busy.contains(key))
                    .help("Chạy lại AI review cho cả PR (1-2 phút). Chỉ cần khi Fetch & check lại vẫn báo đã cũ")
            }
            if chatting { chatChip(pr) }
        case .waitingSettle:
            if pr.reviewedSha == nil {
                USPill(text: "Chưa review", ink: UST.gray, bg: UST.grayBg)
            } else {
                USPill(text: "Có push mới sau review", ink: UST.orange, bg: UST.orangeBg)
                meta("\(drafts.count) draft")
            }
            primary("Review", key, pr: pr) { perform(key, [.review(target: pr.url, usKey: us.key)]) }
        }
    }

    /// Fetches the PR again and re-checks every draft at its head in one call (seconds, no AI).
    private func refreshButton(_ pr: PRRow, kind: USButtonStyle.Kind) -> some View {
        let key = "pr-\(pr.id)"
        return Button("Fetch & check lại") { perform(key, [.refresh(prId: pr.id)]) }
            .buttonStyle(USButtonStyle(kind: kind)).disabled(busy.contains(key))
            .help("Lấy head mới nhất của PR và check lại mọi draft trong 1 lần, không chạy AI")
            .accessibilityLabel("Fetch và check lại draft của \(repoName(pr))")
    }

    /// Posts every open draft of the PR as one GitHub review, after a confirmation that names the counts.
    private func postAllButton(_ pr: PRRow, drafts: [DraftRow], count: Int) -> some View {
        let key = "pr-\(pr.id)"
        let shown = Binding(get: { confirmPostAll == pr.id }, set: { if !$0 { confirmPostAll = nil } })
        return Button("Post tất cả (\(count))") { confirmPostAll = pr.id }
            .buttonStyle(USButtonStyle(kind: .primary)).disabled(busy.contains(key))
            .help("Gộp mọi draft đang mở thành 1 GitHub review")
            .accessibilityLabel("Post tất cả \(count) draft của \(repoName(pr))")
            .alert("Post tất cả draft?", isPresented: shown) {
                Button("Post") { perform(key, [.postAll(prId: pr.id)]) }
                Button("Hủy", role: .cancel) {}
            } message: {
                Text(USReviewNav.postAllPrompt(drafts, label: USReviewLogic.prLabel(pr)))
            }
    }

    /// The card's action button; an open Warp chat shows its chip next to it and never disables it.
    @ViewBuilder private func primary(_ title: String, _ key: String, pr: PRRow, _ action: @escaping () -> Void) -> some View {
        if pr.chatSession != nil { chatChip(pr) }
        Button(title, action: action).buttonStyle(USButtonStyle(kind: .primary)).disabled(busy.contains(key))
    }

    /// Shows the PR has an open Warp chat (actions stay enabled), plus `us chat-end` to stop it.
    private func chatChip(_ pr: PRRow) -> some View {
        let key = "chatEnd-\(pr.id)"
        return HStack(spacing: 4) {
            USPill(text: "💬 Đang chat trong Warp", ink: UST.purple, bg: UST.purpleBg).help("PR này đang có chat Warp mở; bạn vẫn thao tác được ở đây")
            Button("■ End chat") { perform(key, [.chatEnd(prId: pr.id)]) }
                .buttonStyle(USButtonStyle(kind: .destructive)).disabled(busy.contains(key))
                .help("Dừng chat Warp của PR này và mở khóa")
                .accessibilityLabel("End chat Warp của \(repoName(pr))")
        }
    }

    private func meta(_ s: String) -> some View {
        Text(s).font(.system(size: 12)).foregroundStyle(UST.muted).lineLimit(1).fixedSize()
    }

    private func relatedCard(_ pr: PRRow, us: USRow) -> some View {
        let key = "pr-\(pr.id)"
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(repoName(pr)).font(.system(size: 13, weight: .semibold)).foregroundStyle(UST.ink2).fixedSize()
                Text(pr.title).font(.system(size: 12)).foregroundStyle(UST.muted).lineLimit(1)
                Spacer(minLength: 6)
                USPill(text: "Liên quan · key chỉ có trong mô tả", ink: UST.purple, bg: UST.purpleBg)
                Button("Thêm vào US") { perform(key, [.link(url: pr.url, key: us.key)]) }
                    .buttonStyle(USButtonStyle(kind: .primary)).disabled(busy.contains(key))
                    .accessibilityLabel("Thêm \(repoName(pr)) vào \(us.key)")
            }
            errorLine(key)
        }
        .padding(.vertical, 10).padding(.horizontal, 14)
        .background(UST.related, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(UST.relatedRing, lineWidth: 1))
    }

    // MARK: draft cards

    private static let severityColors: [String: (Color, Color)] = [
        "blocker": (UST.red, UST.redBg), "major": (UST.orange, UST.orangeBg), "minor": (UST.blue, UST.blueBg),
        "nit": (UST.gray, UST.grayBg), "question": (UST.purple, UST.purpleBg),
    ]

    private func location(_ d: DraftRow) -> String? {
        guard let path = d.path else { return nil }
        return d.line.map { "\(path):\($0)" } ?? path
    }

    private func draftCard(_ d: DraftRow, pr: PRRow) -> some View {
        let stale = d.status == "stale"
        let selected = selectedDraft == d.id
        let sev = Self.severityColors[d.severity] ?? (UST.gray, UST.grayBg)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                USPill(text: d.severity, ink: sev.0, bg: sev.1)
                if let loc = location(d) {
                    Text(loc).font(.system(size: 11, design: .monospaced)).foregroundStyle(UST.monoInk).lineLimit(1).truncationMode(.head)
                        .padding(.horizontal, 5).padding(.vertical, 1).background(UST.monoBg, in: RoundedRectangle(cornerRadius: 4))
                        .help(loc)
                }
                Text(d.skill).font(.system(size: 11, weight: .semibold)).foregroundStyle(UST.purple).lineLimit(1)
                if stale { USPill(text: "⚠ Đã cũ", ink: UST.orange, bg: UST.orangeBg) }
                if d.updatedAfterChat { USPill(text: "✎ Đã cập nhật sau chat", ink: UST.green, bg: UST.greenBg) }
                if USReviewNav.viBody(d) == nil { USPill(text: "Chưa có bản VI", ink: UST.gray, bg: UST.grayBg) }
                Spacer(minLength: 0)
            }
            if stale {
                Text("Dòng \(d.line.map(String.init) ?? "?") không còn khớp code ở \(pr.headSha.prefix(7)). Bấm “Fetch & check lại” trên PR; nếu vẫn cũ thì Recheck bằng AI hoặc Bỏ.")
                    .font(.system(size: 12)).foregroundStyle(UST.orangeStrong)
                    .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                    .background(UST.orangeBg, in: RoundedRectangle(cornerRadius: 6))
            }
            if editing[d.id] != nil {
                editArea(d, pr: pr)
            } else {
                draftBody(d)
                if dropping[d.id] != nil { dropArea(d, pr: pr) } else { actionRow(d, pr: pr) }
            }
            errorLine("draft-\(d.id)")
        }
        .padding(.vertical, 10).padding(.horizontal, 12)
        .background(stale ? UST.staleBg : UST.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? UST.accent : stale ? UST.staleRing : UST.hairline,
                                                         lineWidth: selected ? 2 : stale ? 1.5 : 0.5))
        .contentShape(Rectangle())
        .onTapGesture { selectedDraft = d.id }
        .id("draft-\(d.id)")
    }

    @ViewBuilder private func draftBody(_ d: DraftRow) -> some View {
        let more = showMore.contains(d.id)
        let vi = USReviewNav.viBody(d)
        let en = vi == nil || showEN.contains(d.id)
        let styled = { Text(en ? d.body : vi ?? d.body).font(.system(size: 12.5)).lineSpacing(2) }
        styled().foregroundStyle(UST.body)
            .lineLimit(more ? nil : 3).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { h in clampedHeight[d.id] = h }
            // Same text, unclamped and invisible, at the same width: taller means the 3-line clamp cut something.
            .background(alignment: .topLeading) {
                styled().fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).hidden()
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { h in fullHeight[d.id] = h }
                    .accessibilityHidden(true)
            }
        let clipped = more || (fullHeight[d.id] ?? 0) > (clampedHeight[d.id] ?? 0) + 1
        if clipped || vi != nil {
            HStack(spacing: 12) {
                if clipped {
                    Button(more ? "Thu gọn" : "Xem thêm") { if more { showMore.remove(d.id) } else { showMore.insert(d.id) } }
                        .accessibilityValue(more ? "đang mở rộng" : "đang thu gọn")
                }
                if vi != nil {
                    Button(en ? "Xem bản VI" : "Xem bản EN") { if en { showEN.remove(d.id) } else { showEN.insert(d.id) } }
                        .help(en ? "Đang xem bản EN, bản sẽ post lên GitHub" : "Bản EN là bản sẽ post lên GitHub")
                }
            }
            .buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(UST.accent)
        }
    }

    private func actionRow(_ d: DraftRow, pr: PRRow) -> some View {
        let allowed = USReviewLogic.draftActions(d)
        let stale = d.status == "stale"
        let busyD = busy.contains("draft-\(d.id)")
        func button(_ title: String, _ a: DraftAction, _ kind: USButtonStyle.Kind, _ id: String?) -> some View {
            let hint = stale && (a == .post || a == .pending) ? "Đã cũ: bấm “Fetch & check lại” trên PR"
                : id.flatMap { shortcuts.combo($0)?.display }.map { "Phím tắt: \($0)" } ?? title
            return Button(title) { act(a, d, pr: pr) }
                .buttonStyle(USButtonStyle(kind: kind))
                .disabled(busyD || !allowed.contains(a))
                .help(hint)
                .accessibilityLabel("\(title) draft, \(d.severity)\(location(d).map { ", \($0)" } ?? "")")
        }
        return HStack(spacing: 6) {
            button("Post", .post, stale ? .secondary : .primary, "usreview.post")
            button("Pending", .pending, .secondary, "usreview.pending")
            button("⌘ Chat in Warp", .chat, .chat, "usreview.chat")
            if !stale { button("Sửa", .edit, .secondary, "usreview.edit") }
            button("Bỏ", .drop, .destructive, "usreview.drop")
            if busyD { ProgressView().controlSize(.mini) }
        }
    }

    private func editArea(_ d: DraftRow, pr: PRRow) -> some View {
        let text = Binding(get: { editing[d.id] ?? "" }, set: { editing[d.id] = $0 })
        let busyD = busy.contains("draft-\(d.id)")
        let ok = USReviewNav.canSubmit(.edit, d, text: editing[d.id] ?? "")
        return VStack(alignment: .leading, spacing: 6) {
            Text("Sửa bản EN, bản này sẽ post lên GitHub").font(.system(size: 12, weight: .medium)).foregroundStyle(UST.ink2)
            TextEditor(text: text).font(.system(size: 12.5)).scrollContentBackground(.hidden)
                .frame(minHeight: 90).padding(4)
                .background(UST.field, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(focus == .edit(d.id) ? UST.accent : Color.clear, lineWidth: 2))
                .focused($focus, equals: .edit(d.id))
                .accessibilityLabel("Nội dung draft bản EN, sẽ post lên GitHub")
            HStack(spacing: 6) {
                Button("Lưu") { saveEdit(d, pr: pr) }.buttonStyle(USButtonStyle(kind: .primary))
                    .disabled(busyD || !ok).help(blockedHint(d, pr: pr) ?? "Lưu bản EN")
                Button("Hủy") { editing[d.id] = nil }.buttonStyle(USButtonStyle()).disabled(busyD)
                if busyD { ProgressView().controlSize(.mini) }
            }
        }
    }

    private func dropArea(_ d: DraftRow, pr: PRRow) -> some View {
        let reason = Binding(get: { dropping[d.id] ?? "" }, set: { dropping[d.id] = $0 })
        let ok = USReviewNav.canSubmit(.drop, d, text: dropping[d.id] ?? "") && !busy.contains("draft-\(d.id)")
        return HStack(spacing: 6) {
            Text("Lý do").font(.system(size: 12, weight: .medium)).foregroundStyle(UST.ink2)
            TextField("Lý do (bắt buộc)", text: reason).textFieldStyle(.plain).font(.system(size: 12))
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(UST.field, in: RoundedRectangle(cornerRadius: 7))
                .focused($focus, equals: .drop(d.id))
                .onSubmit { if ok { drop(d, pr: pr) } }
                .accessibilityLabel("Lý do bỏ, bắt buộc")
            Button("Bỏ") { drop(d, pr: pr) }.buttonStyle(USButtonStyle(kind: .destructive)).disabled(!ok)
                .help("Bỏ draft")
            Button("Hủy") { dropping[d.id] = nil }.buttonStyle(USButtonStyle()).disabled(busy.contains("draft-\(d.id)"))
        }
    }

    /// Why an open Edit can't be saved right now (went stale), if blocked.
    private func blockedHint(_ d: DraftRow, pr: PRRow) -> String? {
        d.status == "stale" ? "Đã cũ: bấm “Fetch & check lại” trên PR" : nil
    }

    /// Latest store copy, so a click handler never acts on a row captured before a stale change.
    private func current(_ d: DraftRow) -> DraftRow {
        store.snapshot.draftsByPR[d.prId]?.first { $0.id == d.id } ?? d
    }

    private func errorLine(_ key: String) -> some View {
        Group {
            if let e = errors[key] {
                Text(e).font(.system(size: 12)).foregroundStyle(UST.red).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func relative(_ t: Double) -> String {
        Date(timeIntervalSince1970: t).formatted(.relative(presentation: .named).locale(Locale(identifier: "vi_VN")))
    }

    // MARK: actions

    /// Runs the CLI actions in order (stops at the first failure); the result shows up through the store's live reload.
    private func perform(_ key: String, _ actions: [USReviewCLIAction], onSuccess: @escaping () -> Void = {}) {
        guard !busy.contains(key), !actions.isEmpty else { return }
        busy.insert(key)
        errors[key] = nil
        Task { @MainActor in
            var failure: String?
            for a in actions {
                let r = await USReviewCLI.run(a)
                if let m = USReviewCLI.bannerMessage(code: r.code, stderr: r.stderr) { failure = m; break }
            }
            busy.remove(key)
            errors[key] = failure
            if failure == nil { onSuccess() }
            store.reload()
        }
    }

    private func act(_ a: DraftAction, _ d: DraftRow, pr: PRRow) {
        guard USReviewLogic.draftActions(d).contains(a), !busy.contains("draft-\(d.id)") else { return }
        selectedDraft = d.id
        let key = "draft-\(d.id)"
        switch a {
        case .post: perform(key, [.post(id: d.id)])
        case .pending: perform(key, [.pending(id: d.id)])
        case .chat: perform(key, [.chat(id: d.id)])
        case .recheck: perform(key, [.recheck(target: pr.url)])
        case .edit:
            dropping[d.id] = nil
            editing[d.id] = d.body
            DispatchQueue.main.async { focus = .edit(d.id) }
        case .drop:
            editing[d.id] = nil
            dropping[d.id] = ""
            DispatchQueue.main.async { focus = .drop(d.id) }
        }
    }

    private func drop(_ d: DraftRow, pr: PRRow) {
        let reason = (dropping[d.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard USReviewNav.canSubmit(.drop, current(d), text: reason) else { return }
        perform("draft-\(d.id)", [.drop(id: d.id, reason: reason)]) { dropping[d.id] = nil }
    }

    private func saveEdit(_ d: DraftRow, pr: PRRow) {
        let key = "draft-\(d.id)"
        guard let body = editing[d.id], !busy.contains(key),
              USReviewNav.canSubmit(.edit, current(d), text: body) else { return }
        busy.insert(key)
        errors[key] = nil
        Task { @MainActor in
            let r = await USReviewCLI.edit(id: d.id, body: body)
            busy.remove(key)
            errors[key] = USReviewCLI.bannerMessage(code: r.code, stderr: r.stderr)
            if r.ok { editing[d.id] = nil }
            store.reload()
        }
    }

    private func follow() {
        let key = followKey.trimmingCharacters(in: .whitespaces).uppercased()
        guard !key.isEmpty else { return }
        perform("follow", [.follow(key: key)]) { followKey = ""; selectedUS = key }
    }

    private func pasteLink() {
        let url = pasteURL.trimmingCharacters(in: .whitespaces)
        guard !url.isEmpty, !busy.contains("paste") else { return }
        guard url.contains("github.com/"), url.contains("/pull/") else { errors["paste"] = "Không phải link PR GitHub."; return }
        busy.insert("paste")
        errors["paste"] = nil
        Task { @MainActor in
            let r = await USReviewCLI.run(.link(url: url, key: nil))
            busy.remove("paste")
            if r.code == 2 { pendingLink = PendingLink(url: url); return }
            errors["paste"] = USReviewCLI.bannerMessage(code: r.code, stderr: r.stderr)
            store.reload()
            if r.ok { pasteURL = ""; reveal(url) }
        }
    }

    private func reveal(_ url: String) {
        for us in store.groups.active {
            if let pr = snap.prsByUS[us.key]?.first(where: { url.hasPrefix($0.url) }) {
                selectedUS = us.key
                expanded.insert(pr.id)
                return
            }
        }
    }

    // MARK: keyboard

    private var draftOrder: [(DraftRow, PRRow)] {
        guard let us = currentUS else { return [] }
        let all = mainPRs(us.key)
        let ordered = all.filter { $0.missedAt != nil } + all.filter { $0.missedAt == nil }
        return ordered.flatMap { pr in USReviewNav.visibleDrafts(snap.draftsByPR[pr.id] ?? []).map { ($0, pr) } }
    }

    private func installKeys() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in handleKey(e) ? nil : e }
    }

    private func removeKeys() {
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
    }

    private func handleKey(_ e: NSEvent) -> Bool {
        guard let key = USReviewNav.eventKey(keyCode: e.keyCode, chars: e.charactersIgnoringModifiers),
              let id = USReviewNav.actionId(key: key, mods: e.modifierFlags, map: shortcuts.map) else { return false }
        let window = e.window
        let route = USReviewNav.shouldRoute(
            tabSelected: app.tab == .usReview && window != nil && window === NSApp.mainWindow,
            textEditing: window?.firstResponder is NSText,
            modalOpen: showHealth || pendingLink != nil || app.showPalette || window?.attachedSheet != nil)
        guard route, store.engineInstalled else { return false }
        let order = draftOrder
        switch id {
        case "usreview.next", "usreview.prev":
            if let next = USReviewNav.step(order.map(\.0.id), from: selectedDraft, by: id == "usreview.next" ? 1 : -1) {
                selectedDraft = next
                if let pr = order.first(where: { $0.0.id == next })?.1 { expanded.insert(pr.id) }
            }
        default:
            let map: [String: DraftAction] = ["usreview.post": .post, "usreview.pending": .pending, "usreview.chat": .chat, "usreview.edit": .edit, "usreview.drop": .drop]
            if let a = map[id], let hit = order.first(where: { $0.0.id == selectedDraft }) { act(a, hit.0, pr: hit.1) }
        }
        return true
    }

    // MARK: sheets

    private var healthSheet: some View {
        let h = store.health
        return VStack(alignment: .leading, spacing: 12) {
            Text("Tình trạng run").font(.system(size: 15, weight: .bold)).foregroundStyle(UST.ink)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let h {
                        healthSection("Run lỗi (7 ngày qua)", empty: h.failedRuns.isEmpty ? "Không có run lỗi" : nil) {
                            ForEach(h.failedRuns) { r in
                                healthRow(title: r.pr, detail: "\(relative(r.at)) — \(r.error ?? "không có nội dung lỗi")", error: errors["health-\(r.runId)"],
                                          action: "Thử lại", busyKey: "health-\(r.runId)", run: [.recheck(target: r.pr)])
                            }
                        }
                        healthSection("Run bị treo", empty: h.stuckRuns.isEmpty ? "Không có run bị treo" : nil) {
                            ForEach(h.stuckRuns) { r in
                                healthRow(title: r.pr, detail: "chạy từ \(relative(r.startedAt))", error: errors["health-\(r.runId)"],
                                          action: "■ Dừng", busyKey: "health-\(r.runId)", run: [.stopRuns(pr: r.pr)])
                            }
                        }
                        healthSection("Tỉ lệ sửa / bỏ theo skill", empty: h.perSkill.isEmpty ? "Chưa có draft" : nil) {
                            ForEach(h.perSkill) { s in
                                HStack {
                                    Text(s.skill).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(UST.ink)
                                    Spacer()
                                    Text("\(s.edited) đã sửa · \(s.dropped) đã bỏ · \(Int((s.editDropRate * 100).rounded()))%").font(.system(size: 12)).foregroundStyle(UST.ink2)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                        if let t = h.lastTick {
                            Text("Lần poll cuối \(relative(t.at)): \(t.outcome)\(t.error.map { " — \($0)" } ?? "")").font(.system(size: 12)).foregroundStyle(UST.ink2)
                        }
                    } else {
                        Text("Không có dữ liệu tình trạng — us CLI không trả về.").font(.system(size: 12)).foregroundStyle(UST.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 420)
            HStack { Spacer(); Button("Đóng") { showHealth = false }.keyboardShortcut(.cancelAction) }
        }
        .padding(20).frame(width: 560)
        .environment(\.colorScheme, .light)
        .onAppear { store.refreshHealth() }
    }

    private func healthSection<C: View>(_ title: String, empty: String?, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.system(size: 11, weight: .semibold)).foregroundStyle(UST.muted)
            if let empty { Text(empty).font(.system(size: 12)).foregroundStyle(UST.muted) }
            content()
        }
    }

    private func healthRow(title: String, detail: String, error: String?, action: String, busyKey: String, run: [USReviewCLIAction]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(UST.ink)
                Text(detail).font(.system(size: 12)).foregroundStyle(UST.ink2).lineLimit(2)
                Spacer()
                Button(action) { perform(busyKey, run) { store.reload() } }
                    .buttonStyle(USButtonStyle(kind: .secondary)).disabled(busy.contains(busyKey))
            }
            if let error { Text(error).font(.system(size: 11.5)).foregroundStyle(UST.red) }
        }
    }

    private func linkPicker(_ link: PendingLink) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("PR này thuộc US nào?").font(.system(size: 15, weight: .bold))
            Text(link.url).font(.system(size: 11, design: .monospaced)).foregroundStyle(UST.muted).lineLimit(1).truncationMode(.middle)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(store.groups.active) { us in
                        Button {
                            pendingLink = nil
                            perform("paste", [.link(url: link.url, key: us.key)]) { pasteURL = ""; selectedUS = us.key; reveal(link.url) }
                        } label: {
                            HStack { Text(us.key).font(.system(size: 13, weight: .semibold)); Text(us.title).foregroundStyle(UST.ink2).lineLimit(1); Spacer() }
                                .padding(.vertical, 4).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 260)
            HStack { Spacer(); Button("Hủy") { pendingLink = nil }.keyboardShortcut(.cancelAction) }
        }
        .padding(20).frame(width: 460)
        .environment(\.colorScheme, .light)
    }
}
