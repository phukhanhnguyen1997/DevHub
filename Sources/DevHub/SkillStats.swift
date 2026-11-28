import Foundation
import SQLite3

// MARK: - Model

// One invocation of a skill plus what happened right after it (the "window").
struct SkillRun: Codable, Identifiable, Hashable {
    var id: String { session + "|" + ts + "|" + name }
    let source: String
    let session: String
    let ts: String
    let name: String
    let userInvoked: Bool
    let prompt: String
    let tools: Int
    let failed: Int
    let turns: Int
    let tokens: Int
    let reworked: Bool
    let completed: Bool

    var date: Date { SkillAnalyzer.iso(ts) ?? .distantPast }
    var autoScore: Int { SkillAnalyzer.score(self) }
}

enum SkillEv {
    case skill(name: String, user: Bool, ts: String)
    case user(String)
    case tool(ok: Bool)
    case turn
    case usage(Int)
}

// MARK: - Analyzer (pure, tested)

enum SkillAnalyzer {
    static let windowTurns = 25   // only the first turns after the skill count as its outcome
    static let reworkLookahead = 5 // user messages after the skill that may be a correction

    nonisolated(unsafe) private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    nonisolated(unsafe) private static let isoPlain = ISO8601DateFormatter()
    static func iso(_ s: String) -> Date? { isoFrac.date(from: s) ?? isoPlain.date(from: s) }

    private static let correction = try! NSRegularExpression(
        pattern: "(không phải|không đúng|ko đúng|\\bsai\\b|chưa đúng|làm lại|sửa lại|\\bwrong\\b|\\bincorrect\\b|\\brevert\\b|\\bundo\\b|\\bredo\\b|not what|\\bnope\\b|that's not|try again|\\bagain\\b)",
        options: [.caseInsensitive])

    static func isCorrection(_ text: String) -> Bool {
        guard text.count <= 160 else { return false }
        return correction.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func str(after key: String, in line: Substring) -> String? {
        guard let r = line.range(of: key, options: .backwards) else { return nil }
        let rest = line[r.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return String(rest[..<end])
    }

    private static func int(after key: String, in line: Substring) -> Int? {
        guard let r = line.range(of: key) else { return nil }
        return Int(line[r.upperBound...].prefix { $0.isNumber })
    }

    // Reads the events we care about from a Copilot events.jsonl; everything else is skipped without JSON parsing.
    static func parse(_ text: String) -> [SkillEv] {
        var out: [SkillEv] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            guard line.hasPrefix("{\"type\":\"") else { continue }
            if line.hasPrefix("{\"type\":\"skill.invoked\"") {
                guard let obj = json(line), let d = obj["data"] as? [String: Any], let name = d["name"] as? String else { continue }
                out.append(.skill(name: name, user: (d["trigger"] as? String) == "user-invoked", ts: (obj["timestamp"] as? String) ?? ""))
            } else if line.hasPrefix("{\"type\":\"user.message\"") {
                if let obj = json(line), let d = obj["data"] as? [String: Any], let c = d["content"] as? String, !c.isEmpty { out.append(.user(c)) }
            } else if line.hasPrefix("{\"type\":\"tool.execution_complete\"") {
                // "success" is written before the (possibly huge) result, so the first hit is the real flag.
                if let r = line.range(of: "\"success\":") { out.append(.tool(ok: line[r.upperBound...].hasPrefix("true"))) }
            } else if line.hasPrefix("{\"type\":\"assistant.turn_start\"") {
                out.append(.turn)
            } else if line.hasPrefix("{\"type\":\"session.usage_record\"") {
                let n = (int(after: "\"inputTokens\":", in: line) ?? 0) + (int(after: "\"outputTokens\":", in: line) ?? 0)
                out.append(.usage(n))
            }
        }
        return out
    }

    private static func json(_ line: Substring) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
    }

    static func runs(source: String, session: String, events: [SkillEv]) -> [SkillRun] {
        var out: [SkillRun] = []
        var lastUser = ""
        for (i, e) in events.enumerated() {
            if case let .user(t) = e { lastUser = t }
            guard case let .skill(name, user, ts) = e else { continue }
            var tools = 0, failed = 0, turns = 0, tokens = 0, users = 0
            var rework = false, lastToolOK = true
            window: for e2 in events[(i + 1)...] {
                switch e2 {
                case .skill: break window
                case .turn:
                    if turns >= windowTurns { break window }
                    turns += 1
                case let .tool(ok): tools += 1; if !ok { failed += 1 }; lastToolOK = ok
                case let .usage(n): tokens += n
                case let .user(t):
                    users += 1
                    if users <= reworkLookahead && isCorrection(t) { rework = true }
                }
            }
            let prompt = lastUser.replacingOccurrences(of: "\n", with: " ")
            out.append(SkillRun(source: source, session: session, ts: ts, name: name, userInvoked: user,
                                prompt: String(prompt.prefix(160)), tools: tools, failed: failed, turns: turns,
                                tokens: tokens, reworked: rework, completed: turns >= 1 && lastToolOK))
        }
        return out
    }

    // 100 = ran cleanly. Penalties come from observable outcomes only.
    static func score(_ r: SkillRun) -> Int {
        var s = 100.0
        if r.tools > 0 { s -= 40 * Double(r.failed) / Double(r.tools) }
        if r.reworked { s -= 25 }
        if !r.completed { s -= 25 }
        if r.turns >= windowTurns { s -= 10 }
        return Int(max(0, min(100, s)).rounded())
    }
}

// MARK: - Aggregation (pure, tested)

struct SkillRow: Identifiable {
    enum Flag { case none, review }
    var id: String { name }
    let name: String
    let runs: [SkillRun]
    let score: Int
    let userCount: Int
    let agentCount: Int
    let failPct: Int
    let reworks: Int
    let up: Int
    let down: Int
    let last: Date
    let spark: [Int]
    let avgTurns: Int
    let avgTokens: Int
    var count: Int { runs.count }
    var flag: Flag { count >= 3 && score < 60 ? .review : .none }
}

func effectiveScore(_ r: SkillRun, ratings: [String: Int]) -> Int {
    let v = ratings[r.id]
    return v == 1 ? 100 : (v == -1 ? 0 : r.autoScore)
}

func skillRows(_ runs: [SkillRun], ratings: [String: Int], now: Date = Date(), days: Int = 30) -> [SkillRow] {
    let cal = Calendar.current
    let today = cal.startOfDay(for: now)
    return Dictionary(grouping: runs, by: \.name).map { name, rs in
        let sorted = rs.sorted { $0.date > $1.date }
        var spark = [Int](repeating: 0, count: days)
        for r in rs {
            let d = cal.dateComponents([.day], from: cal.startOfDay(for: r.date), to: today).day ?? 0
            if d >= 0 && d < days { spark[days - 1 - d] += 1 }
        }
        let tools = rs.reduce(0) { $0 + $1.tools }, failed = rs.reduce(0) { $0 + $1.failed }
        let scores = rs.map { effectiveScore($0, ratings: ratings) }
        return SkillRow(
            name: name, runs: sorted,
            score: Int((Double(scores.reduce(0, +)) / Double(scores.count)).rounded()),
            userCount: rs.filter(\.userInvoked).count, agentCount: rs.filter { !$0.userInvoked }.count,
            failPct: tools == 0 ? 0 : Int((100 * Double(failed) / Double(tools)).rounded()),
            reworks: rs.filter(\.reworked).count,
            up: rs.filter { ratings[$0.id] == 1 }.count, down: rs.filter { ratings[$0.id] == -1 }.count,
            last: sorted[0].date, spark: spark,
            avgTurns: rs.reduce(0) { $0 + $1.turns } / rs.count, avgTokens: rs.reduce(0) { $0 + $1.tokens } / rs.count)
    }
}

// MARK: - Store: scanning, cache, ratings

private struct CachedFile: Codable { let mtime: Double; let size: Int; let runs: [SkillRun] }

enum SkillScan {
    static let copilotRoot = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".copilot/session-state")
    static let copilotSkills = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".copilot/skills")

    // Reads every session of a tool; unchanged files come from the on-disk cache.
    static func scanCopilot(cachePath: URL, root: URL = copilotRoot) -> (runs: [SkillRun], sessions: Int) {
        var cache = (try? JSONDecoder().decode([String: CachedFile].self, from: Data(contentsOf: cachePath))) ?? [:]
        var all: [SkillRun] = []
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        var seen = Set<String>()
        for d in dirs {
            let f = d.appendingPathComponent("events.jsonl")
            guard let at = try? FileManager.default.attributesOfItem(atPath: f.path),
                  let size = at[.size] as? Int, let mt = (at[.modificationDate] as? Date)?.timeIntervalSince1970 else { continue }
            let key = d.lastPathComponent
            seen.insert(key)
            if let c = cache[key], c.mtime == mt, c.size == size { all += c.runs; continue }
            var runs: [SkillRun] = []
            if let data = try? Data(contentsOf: f, options: .mappedIfSafe), data.range(of: Data("\"skill.invoked\"".utf8)) != nil,
               let text = String(data: data, encoding: .utf8) {
                runs = SkillAnalyzer.runs(source: "copilot", session: key, events: SkillAnalyzer.parse(text))
            }
            cache[key] = CachedFile(mtime: mt, size: size, runs: runs)
            all += runs
        }
        cache = cache.filter { seen.contains($0.key) }
        if let d = try? JSONEncoder().encode(cache) { try? d.write(to: cachePath) }
        return (all, seen.count)
    }

    static func installed() -> [String] {
        let agents = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".agents/skills")
        let items = [copilotSkills, agents].flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
        return Array(Set(items.map(\.lastPathComponent).filter { !$0.hasPrefix(".") })).sorted()
    }
}

@MainActor
final class SkillStore: ObservableObject {
    static let shared = SkillStore()
    @Published var runs: [SkillRun] = []
    @Published var ratings: [String: Int] = [:]
    @Published var installed: [String] = []
    @Published var scanning = false
    @Published var sessions = 0
    @Published var scannedAt: Date?

    private let dbPath = Store.dir.appendingPathComponent("skills.sqlite").path
    private let cachePath = Store.dir.appendingPathComponent("skill-cache.json")

    init() { loadRatings() }

    func refresh() {
        guard !scanning else { return }
        scanning = true
        let cache = cachePath
        DispatchQueue.global(qos: .utility).async {
            let r = SkillScan.scanCopilot(cachePath: cache)
            let inst = SkillScan.installed()
            Task { @MainActor in
                self.runs = r.runs; self.sessions = r.sessions; self.installed = inst
                self.scannedAt = Date(); self.scanning = false
            }
        }
    }

    // MARK: ratings (table skill_ratings)

    private func open() -> OpaquePointer? {
        var db: OpaquePointer?
        guard sqlite3_open(dbPath, &db) == SQLITE_OK else { return nil }
        sqlite3_busy_timeout(db, 3000)
        sqlite3_exec(db, """
            CREATE TABLE IF NOT EXISTS skill_ratings (
              session_id TEXT NOT NULL, event_ts TEXT NOT NULL, skill TEXT NOT NULL,
              rating INTEGER NOT NULL, created TEXT NOT NULL);
            CREATE UNIQUE INDEX IF NOT EXISTS skill_ratings_run ON skill_ratings(session_id, event_ts, skill);
            """, nil, nil, nil)
        return db
    }

    private func loadRatings() {
        guard let db = open() else { return }
        defer { sqlite3_close(db) }
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT session_id, event_ts, skill, rating FROM skill_ratings", -1, &st, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(st) }
        var out: [String: Int] = [:]
        while sqlite3_step(st) == SQLITE_ROW {
            func col(_ i: Int32) -> String { String(cString: sqlite3_column_text(st, i)) }
            let v = Int(sqlite3_column_int(st, 3))
            if v != 0 { out[col(0) + "|" + col(1) + "|" + col(2)] = v }
        }
        ratings = out
    }

    // Pressing the active thumb again clears the rating.
    func rate(_ run: SkillRun, _ value: Int) {
        let v = ratings[run.id] == value ? 0 : value
        if v == 0 { ratings[run.id] = nil } else { ratings[run.id] = v }
        guard let db = open() else { return }
        defer { sqlite3_close(db) }
        var st: OpaquePointer?
        let sql = "INSERT OR REPLACE INTO skill_ratings (session_id, event_ts, skill, rating, created) VALUES (?,?,?,?,?)"
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(st) }
        let tr = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, s) in [run.session, run.ts, run.name].enumerated() { sqlite3_bind_text(st, Int32(i + 1), s, -1, tr) }
        sqlite3_bind_int(st, 4, Int32(v))
        sqlite3_bind_text(st, 5, ISO8601DateFormatter().string(from: Date()), -1, tr)
        sqlite3_step(st)
    }
}
