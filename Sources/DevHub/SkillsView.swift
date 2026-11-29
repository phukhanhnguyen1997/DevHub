import SwiftUI

struct SkillsView: View {
    enum Range: String, CaseIterable, Identifiable {
        case week = "7 days", month = "30 days", all = "All time"
        var id: String { rawValue }
        var days: Int? { switch self { case .week: return 7; case .month: return 30; case .all: return nil } }
    }
    enum Sort: String, CaseIterable, Identifiable {
        case calls = "Most used", score = "Lowest score", recent = "Most recent"
        var id: String { rawValue }
    }

    @ObservedObject private var store = SkillStore.shared
    @State private var range: Range = .month
    @State private var sort: Sort = .calls
    @State private var query = ""
    @State private var open: String?
    @State private var showInfo = false
    @AppStorage("skillsPane") private var pane = "usage"

    private var runs: [SkillRun] {
        guard let d = range.days, let from = Calendar.current.date(byAdding: .day, value: -d, to: Date()) else { return store.runs }
        return store.runs.filter { $0.date >= from }
    }

    private var rows: [SkillRow] {
        var r = skillRows(runs, ratings: store.ratings)
        if !query.isEmpty { r = r.filter { $0.name.localizedCaseInsensitiveContains(query) } }
        switch sort {
        case .calls: r.sort { ($0.count, $0.name) > ($1.count, $1.name) }
        case .score: r.sort { ($0.score, $0.name) < ($1.score, $1.name) }
        case .recent: r.sort { $0.last > $1.last }
        }
        return r
    }

    private var unused: [String] {
        let used = Set(store.runs.map(\.name))
        return store.installed.filter { !used.contains($0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $pane) {
                Text("Usage").tag("usage")
                Text("Wiki").tag("wiki")
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 200)
            .padding(.top, 10).padding(.bottom, 4)
            if pane == "wiki" { SkillWikiView() } else { usageBody }
        }
    }

    @ViewBuilder private var usageBody: some View {
        let all = skillRows(runs, ratings: store.ratings)
        VStack(spacing: 0) {
            header(all)
            Divider()
            if store.runs.isEmpty && !store.scanning {
                ContentUnavailableView("No skill calls found", systemImage: "chart.bar.xaxis",
                                       description: Text("Copilot sessions in ~/.copilot/session-state have no skill.invoked events yet."))
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(rows) { row in
                            SkillRowView(row: row, expanded: open == row.name) {
                                withAnimation(.snappy(duration: 0.2)) { open = open == row.name ? nil : row.name }
                            }
                        }
                        if !unused.isEmpty { unusedSection }
                    }
                    .padding(14)
                }
            }
        }
        .onAppear { store.refresh() }
        .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { _ in store.refresh() }
    }

    private func header(_ all: [SkillRow]) -> some View {
        let calls = all.reduce(0) { $0 + $1.count }
        let avg = calls == 0 ? 0 : all.reduce(0) { $0 + $1.score * $1.count } / calls
        let review = all.filter { $0.flag == .review }.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                tile("Calls", "\(calls)", .blue)
                tile("Skills used", "\(all.count)", .purple)
                tile("Avg score", calls == 0 ? "–" : "\(avg)", scoreColor(avg))
                tile("Need review", "\(review)", review > 0 ? .red : .green)
                Spacer()
                if store.scanning { ProgressView().controlSize(.small) }
                Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .help(store.scannedAt.map { "Scanned \(store.sessions) sessions · \($0.formatted(date: .omitted, time: .shortened))" } ?? "Scan sessions")
                Button { showInfo.toggle() } label: { Image(systemName: "questionmark.circle") }
                    .help("How is the score computed?")
                    .popover(isPresented: $showInfo) { scoreInfo }
            }
            HStack {
                Picker("", selection: $range) { ForEach(Range.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).frame(width: 240).labelsHidden()
                Picker("Sort", selection: $sort) { ForEach(Sort.allCases) { Text($0.rawValue).tag($0) } }
                    .frame(width: 170)
                Spacer()
                TextField("Filter skills", text: $query).textFieldStyle(.roundedBorder).frame(width: 180)
            }
        }
        .padding(14)
    }

    private func tile(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.weight(.semibold)).foregroundStyle(color).monospacedDigit()
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }

    private var scoreInfo: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Score = how cleanly a skill run went (0–100)").font(.headline)
            Text("Looks at the first 25 turns after the skill is called:").font(.caption).foregroundStyle(.secondary)
            Group {
                Text("• Tool failures: up to −40 (share of failed tool calls)")
                Text("• Rework: −25 if one of your next 5 messages is a short correction (\"sai\", \"làm lại\", \"wrong\", \"again\"…)")
                Text("• Not completed: −25 if no follow-up turn or the last tool failed")
                Text("• Long run: −10 if it needed 25+ turns")
                Text("• 👍 counts as 100, 👎 as 0 for that run and overrides the above")
            }.font(.caption)
            Text("It is a hint, not a verdict. Rate runs yourself for the truth. Flagged \"Review\" = 3+ calls and score < 60.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(14).frame(width: 380)
    }

    private var unusedSection: some View {
        DisclosureGroup {
            Text(unused.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
        } label: {
            Label("\(unused.count) installed skills never called", systemImage: "moon.zzz").font(.callout).foregroundStyle(.secondary)
        }
        .padding(.top, 8)
    }
}

func scoreColor(_ s: Int) -> Color { s >= 80 ? .green : (s >= 60 ? .orange : .red) }

private struct SkillRowView: View {
    let row: SkillRow
    let expanded: Bool
    let toggle: () -> Void
    @ObservedObject private var store = SkillStore.shared

    var body: some View {
        VStack(spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 12) {
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(row.name).font(.body.weight(.medium)).lineLimit(1).truncationMode(.middle)
                            if row.flag == .review {
                                Text("Review").font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 1)
                                    .background(Color.red.opacity(0.15), in: Capsule()).foregroundStyle(.red)
                            }
                        }
                        Text("\(row.userCount) you · \(row.agentCount) auto · last \(row.last.formatted(.relative(presentation: .named)))")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .help(row.name)
                    Spacer(minLength: 8)
                    spark.frame(width: 90, height: 22)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("\(row.count)").font(.title3.weight(.semibold)).monospacedDigit()
                        Text("calls").font(.caption2).foregroundStyle(.secondary)
                    }.frame(width: 48, alignment: .trailing)
                    scoreBar
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("\(row.failPct)% fail").font(.caption).foregroundStyle(row.failPct > 15 ? .red : .secondary)
                        Text("\(row.reworks) rework").font(.caption).foregroundStyle(row.reworks > 0 ? .orange : .secondary)
                    }.frame(width: 70, alignment: .trailing)
                    Text("\(row.up > 0 ? "👍\(row.up)" : "") \(row.down > 0 ? "👎\(row.down)" : "")")
                        .font(.caption).frame(width: 52, alignment: .trailing)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expanded { detail }
        }
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
    }

    private var spark: some View {
        let mx = max(1, row.spark.max() ?? 1)
        return HStack(alignment: .bottom, spacing: 1) {
            ForEach(Array(row.spark.enumerated()), id: \.offset) { _, v in
                RoundedRectangle(cornerRadius: 1)
                    .fill(v == 0 ? Color.secondary.opacity(0.2) : Color.accentColor)
                    .frame(height: v == 0 ? 2 : max(3, 22 * CGFloat(v) / CGFloat(mx)))
            }
        }
        .help("Calls per day, last 30 days")
    }

    private var scoreBar: some View {
        VStack(alignment: .trailing, spacing: 3) {
            Text("\(row.score)").font(.title3.weight(.semibold)).foregroundStyle(scoreColor(row.score)).monospacedDigit()
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.2))
                Capsule().fill(scoreColor(row.score)).frame(width: 56 * CGFloat(row.score) / 100)
            }.frame(width: 56, height: 4)
        }.frame(width: 60)
    }

    private var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            Text("Recent runs · avg \(row.avgTurns) turns · \(row.avgTokens.formatted()) tokens")
                .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.top, 8)
            ForEach(row.runs.prefix(8)) { r in runLine(r) }
            if row.runs.count > 8 {
                Text("+ \(row.runs.count - 8) older runs").font(.caption).foregroundStyle(.tertiary).padding(.horizontal, 12).padding(.bottom, 8)
            }
        }
    }

    private func runLine(_ r: SkillRun) -> some View {
        let eff = effectiveScore(r, ratings: store.ratings)
        return HStack(spacing: 8) {
            Text(r.date.formatted(.dateTime.month().day().hour().minute())).font(.caption).foregroundStyle(.secondary).frame(width: 92, alignment: .leading)
            Text(r.userInvoked ? "you" : "auto").font(.caption2).padding(.horizontal, 5).padding(.vertical, 1)
                .background((r.userInvoked ? Color.blue : Color.purple).opacity(0.15), in: Capsule())
            Text(r.prompt.isEmpty ? "—" : r.prompt).font(.caption).lineLimit(1).truncationMode(.tail).help(r.prompt)
            Spacer(minLength: 8)
            if r.failed > 0 { chip("\(r.failed)/\(r.tools) failed", .red) }
            if r.reworked { chip("rework", .orange) }
            if !r.completed { chip("unfinished", .red) }
            chip("\(r.turns) turns", .secondary)
            Text("\(eff)").font(.caption.weight(.semibold)).foregroundStyle(scoreColor(eff)).frame(width: 28, alignment: .trailing)
            ratingButton(r, 1, "hand.thumbsup")
            ratingButton(r, -1, "hand.thumbsdown")
        }
        .padding(.horizontal, 12).padding(.vertical, 5)
    }

    private func chip(_ t: String, _ c: Color) -> some View {
        Text(t).font(.caption2).foregroundStyle(c)
    }

    private func ratingButton(_ r: SkillRun, _ v: Int, _ icon: String) -> some View {
        let on = store.ratings[r.id] == v
        return Button { store.rate(r, v) } label: {
            Image(systemName: on ? icon + ".fill" : icon).foregroundStyle(on ? (v > 0 ? Color.green : Color.red) : Color.secondary)
        }
        .buttonStyle(.plain).help(v > 0 ? "Worked well" : "Did not help")
    }
}
