import SwiftUI
import AppKit

struct SkillWikiView: View {
    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", used = "I use", outdated = "Outdated", missing = "No docs"
        var id: String { rawValue }
    }

    @ObservedObject private var wiki = SkillWikiStore.shared
    @ObservedObject private var usage = SkillStore.shared
    @State private var query = ""
    @State private var category = "All"
    @State private var filter: Filter = .all
    @State private var selected: String?
    @FocusState private var searchFocus: Bool

    private var usedCount: [String: Int] { Dictionary(grouping: usage.runs, by: \.name).mapValues(\.count) }

    // Entries, plus installed skills that have no entry yet, as placeholder rows.
    private var hits: [WikiHit] {
        var all = Array(wiki.entries.values)
        for (n, s) in wiki.installed where wiki.entries[n] == nil {
            var e = WikiEntry(); e.name = n; e.tagline = s.description; e.category = "Other"
            all.append(e)
        }
        all.sort { $0.name < $1.name }
        var r = wikiSearch(all, query: query)
        if category != "All" { r = r.filter { $0.entry.category == category } }
        switch filter {
        case .all: break
        case .used: r = r.filter { usedCount[$0.entry.name, default: 0] > 0 }
        case .outdated: r = r.filter { wiki.status($0.entry.name) == .outdated }
        case .missing: r = r.filter { wiki.status($0.entry.name) == .missing }
        }
        return r
    }

    var body: some View {
        let list = hits
        HSplitView {
            VStack(spacing: 0) {
                toolbar(list.count)
                Divider()
                if list.isEmpty {
                    ContentUnavailableView.search(text: query).frame(maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(list) { h in row(h).id(h.id) }
                            }.padding(8)
                        }
                        .onChange(of: selected) { _, n in if let n { withAnimation { proxy.scrollTo(n, anchor: .center) } } }
                    }
                }
            }
            .frame(minWidth: 300, idealWidth: 360, maxWidth: 460)
            detail(list)
                .frame(minWidth: 380, maxWidth: .infinity)
        }
        .onAppear { wiki.refresh(); searchFocus = true }
        .onChange(of: query) { _, _ in selected = nil }
    }

    // MARK: list

    private func toolbar(_ count: Int) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search use case, keyword, skill… (e.g. \"tạo PR\", \"kafka\", \"review spec\")", text: $query)
                    .textFieldStyle(.plain).focused($searchFocus)
                if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary) }
            }
            .padding(8).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Picker("", selection: $category) {
                    Text("All categories").tag("All")
                    ForEach(wikiCategories, id: \.self) { c in Text(c).tag(c) }
                }.labelsHidden().frame(maxWidth: 170)
                Picker("", selection: $filter) {
                    ForEach(Filter.allCases) { f in Text(label(f)).tag(f) }
                }.labelsHidden().frame(maxWidth: 140)
                Spacer()
                Text("\(count)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                Button { wiki.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .help("Reload wiki and installed skills")
            }
        }
        .padding(10)
    }

    private func label(_ f: Filter) -> String {
        switch f {
        case .all: return "All skills"
        case .used: return "I use"
        case .outdated: return "Outdated (\(wiki.count(.outdated)))"
        case .missing: return "No docs (\(wiki.count(.missing)))"
        }
    }

    private func row(_ h: WikiHit) -> some View {
        let e = h.entry
        let on = selected == e.name
        let st = wiki.status(e.name)
        let n = usedCount[e.name, default: 0]
        return Button { selected = e.name } label: {
            HStack(alignment: .top, spacing: 8) {
                Circle().fill(categoryColor(e.category)).frame(width: 8, height: 8).padding(.top, 5)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(e.name).font(.body.weight(.medium)).lineLimit(1).truncationMode(.middle)
                        if st == .outdated { badge("outdated", .orange) }
                        if st == .missing { badge("no docs", .gray) }
                        if st == .removed { badge("not installed", .gray) }
                        Spacer(minLength: 0)
                        if n > 0 { Text("\(n)×").font(.caption2).foregroundStyle(.secondary).help("You called it \(n) times") }
                    }
                    Text(e.tagline).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    if !h.snippet.isEmpty {
                        Text(h.snippet).font(.caption2).foregroundStyle(.tint).lineLimit(2).help(h.snippet)
                    }
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(on ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(e.name + "\n" + e.tagline)
    }

    private func badge(_ t: String, _ c: Color) -> some View {
        Text(t).font(.caption2.weight(.semibold)).padding(.horizontal, 5).padding(.vertical, 1)
            .background(c.opacity(0.18), in: Capsule()).foregroundStyle(c)
    }

    // MARK: detail

    @ViewBuilder private func detail(_ list: [WikiHit]) -> some View {
        let name = selected ?? list.first?.id
        if let name, let e = wiki.entries[name] {
            EntryDetail(entry: e, status: wiki.status(name), installed: wiki.installed[name], calls: usedCount[name, default: 0],
                        score: scoreFor(name), known: Set(wiki.allNames)) { selected = $0 }
                .id(name)
        } else if let name, let s = wiki.installed[name] {
            MissingDetail(skill: s)
        } else {
            ContentUnavailableView("Select a skill", systemImage: "books.vertical", description: Text("Search by what you want to do."))
        }
    }

    private func scoreFor(_ name: String) -> Int? {
        skillRows(usage.runs.filter { $0.name == name }, ratings: usage.ratings).first?.score
    }
}

private struct MissingDetail: View {
    let skill: InstalledSkill
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(skill.name).font(.title2.weight(.semibold))
            Text("No wiki entry yet").foregroundStyle(.orange)
            Text(skill.description).textSelection(.enabled)
            Text("Ask Copilot to document it:").font(.caption).foregroundStyle(.secondary)
            copyBox("Đọc skill \(skill.name) và viết wiki entry cho nó (devhub-wiki status / stamp).")
            Spacer()
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private func copyBox(_ text: String) -> some View {
    HStack(alignment: .top, spacing: 8) {
        Text(text).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        CopyButton(text: text)
    }
    .padding(10).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
}

private struct CopyButton: View {
    let text: String
    @State private var done = false
    var body: some View {
        Button {
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
            done = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { done = false }
        } label: { Image(systemName: done ? "checkmark" : "doc.on.doc").foregroundStyle(done ? .green : .secondary) }
        .buttonStyle(.plain).help("Copy")
    }
}

private struct EntryDetail: View {
    let entry: WikiEntry
    let status: WikiStatus
    let installed: InstalledSkill?
    let calls: Int
    let score: Int?
    let known: Set<String>
    let open: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if !entry.summary.isEmpty { Text(entry.summary).font(.body).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                if status == .outdated {
                    Label("SKILL.md changed since this entry was written. Ask Copilot to re-read the skill and update the wiki.", systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                        .font(.callout).padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }
                bullets("Khi nào dùng", "checkmark.circle", .green, entry.whenToUse)
                bullets("Không nên dùng khi", "xmark.circle", .red, entry.whenNotToUse)
                useCases
                examples
                invocation
                HStack(alignment: .top, spacing: 24) {
                    bullets("Đầu vào", "arrow.down.circle", .blue, entry.inputs)
                    bullets("Đầu ra", "arrow.up.circle", .purple, entry.outputs)
                }
                steps
                bullets("Lưu ý", "exclamationmark.triangle", .orange, entry.caveats)
                related
                footer
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(entry.name).font(.title.weight(.semibold)).textSelection(.enabled)
                Text(entry.category).font(.caption.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 2)
                    .background(categoryColor(entry.category).opacity(0.18), in: Capsule()).foregroundStyle(categoryColor(entry.category))
                Spacer()
            }
            Text(entry.tagline).font(.title3).foregroundStyle(.secondary).textSelection(.enabled)
            HStack(spacing: 12) {
                if !entry.invocation.slash.isEmpty {
                    HStack(spacing: 4) { Text(entry.invocation.slash).font(.system(.callout, design: .monospaced)); CopyButton(text: entry.invocation.slash) }
                }
                if calls > 0 {
                    Label("\(calls) calls" + (score.map { " · score \($0)" } ?? ""), systemImage: "chart.bar")
                        .font(.caption).foregroundStyle(score.map(scoreColor) ?? .secondary)
                } else {
                    Label("never called", systemImage: "moon.zzz").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func section(_ title: String, _ icon: String, _ color: Color) -> some View {
        Label(title, systemImage: icon).font(.headline).foregroundStyle(color)
    }

    @ViewBuilder private func bullets(_ title: String, _ icon: String, _ color: Color, _ items: [String]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                section(title, icon, color)
                ForEach(Array(items.enumerated()), id: \.offset) { _, t in
                    HStack(alignment: .top, spacing: 6) {
                        Text("•").foregroundStyle(.secondary)
                        Text(t).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    @ViewBuilder private var useCases: some View {
        if !entry.useCases.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                section("Use cases", "lightbulb", .yellow)
                ForEach(Array(entry.useCases.enumerated()), id: \.offset) { _, u in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(u.title).font(.callout.weight(.semibold))
                        Text(u.scenario).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .textSelection(.enabled)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    @ViewBuilder private var examples: some View {
        if !entry.examples.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                section("Ví dụ (copy để dùng)", "terminal", .green)
                ForEach(Array(entry.examples.enumerated()), id: \.offset) { _, x in
                    VStack(alignment: .leading, spacing: 4) {
                        copyBox(x.prompt)
                        if !x.note.isEmpty { Text("→ " + x.note).font(.caption).foregroundStyle(.secondary).padding(.leading, 4) }
                    }
                }
            }
        }
    }

    @ViewBuilder private var invocation: some View {
        let i = entry.invocation
        if !i.auto.isEmpty || !i.needs.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                section("Cách gọi", "play.circle", .blue)
                if !i.slash.isEmpty { Text("Gõ: \(i.slash)").textSelection(.enabled) }
                if !i.auto.isEmpty { Text("Tự động: " + i.auto).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                ForEach(Array(i.needs.enumerated()), id: \.offset) { _, n in
                    Label(n, systemImage: "wrench.and.screwdriver").font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var steps: some View {
        if !entry.steps.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                section("Các bước chính", "list.number", .indigo)
                ForEach(Array(entry.steps.enumerated()), id: \.offset) { i, s in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(i + 1)").font(.caption.weight(.bold)).frame(width: 20, height: 20)
                            .background(Color.indigo.opacity(0.15), in: Circle())
                        Text(s).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    @ViewBuilder private var related: some View {
        if !entry.related.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                section("Skill liên quan", "link", .teal)
                FlowChips(items: entry.related, known: known, open: open)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            if !entry.keywords.isEmpty {
                Text(entry.keywords.joined(separator: " · ")).font(.caption).foregroundStyle(.tertiary).textSelection(.enabled)
            }
            HStack(spacing: 12) {
                if let p = installed?.path {
                    Button("Open SKILL.md") { NSWorkspace.shared.open(URL(fileURLWithPath: p)) }
                    Button("Reveal") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)]) }
                    Text(p).font(.caption2).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle).help(p)
                } else {
                    Text("Skill is no longer installed").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let d = ISO8601DateFormatter().date(from: entry.updated) {
                    Text("wiki updated \(d.formatted(date: .abbreviated, time: .omitted))").font(.caption2).foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.link).font(.caption)
        }
    }
}

// Lays children out left to right and wraps to a new line when the row is full.
private struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 400
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > w && x > 0 { x = 0; y += row + spacing; row = 0 }
            x += s.width + spacing; row = max(row, s.height)
        }
        return CGSize(width: w, height: y + row)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > b.maxX && x > b.minX { x = b.minX; y += row + spacing; row = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: .unspecified)
            x += s.width + spacing; row = max(row, s.height)
        }
    }
}

private struct FlowChips: View {
    let items: [String]
    let known: Set<String>
    let open: (String) -> Void
    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(items.prefix(16), id: \.self) { n in
                let ok = known.contains(n)
                Button { if ok { open(n) } } label: {
                    Text(n).font(.caption).padding(.horizontal, 8).padding(.vertical, 3)
                        .background((ok ? Color.accentColor : Color.gray).opacity(0.15), in: Capsule())
                }.buttonStyle(.plain).disabled(!ok)
            }
        }
    }
}
