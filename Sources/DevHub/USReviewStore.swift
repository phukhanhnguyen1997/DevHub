import Foundation
import SQLite3

// Row models mirror the engine's tables (us-review/src/db.mjs). DevHub only reads them; every action goes through the `us` CLI.
struct USRow: Equatable, Identifiable {
    var key: String, title: String, state: String, jiraStatus: String
    var addedAt: Double, stoppedAt: Double?, reopenedAt: Double?, dismissedAt: Double?
    var id: String { key }
}

struct PRRow: Equatable, Identifiable {
    var id: Int64
    var repo: String, number: Int, title: String, url: String, headRef: String, headSha: String
    var isDraft: Bool, state: String
    var lastPushAt: Double
    var reviewedSha: String?, chatSession: String?
    var link: String, missedAt: Double?   // from pr_us, for the US this row is listed under
    var manualReviewSha: String? = nil    // head no review skill routes to; the user reviews it by hand
}

struct RunRow: Equatable, Identifiable {
    var id: Int64
    var usKey: String, prId: Int64, trigger: String, mode: String, headSha: String
    var status: String, attempts: Int
    var queuedAt: Double, startedAt: Double?, finishedAt: Double?, error: String?
}

struct DraftRow: Equatable, Identifiable {
    var id: Int64
    var runId: Int64, usKey: String, prId: Int64, kind: String, severity: String
    var path: String?, line: Int?, lineText: String?, body: String, skill: String, headSha: String
    var status: String, edited: Bool, updatedAfterChat: Bool, githubUrl: String?
    var createdAt: Double
    var bodyVi: String? = nil   // Vietnamese copy (engine schema v2); `body` is the English text that gets posted
}

struct ProposalRow: Equatable, Identifiable {
    var id: Int64
    var usKey: String, section: String, text: String, status: String, createdAt: Double
}

struct TickRow: Equatable {
    var at: Double, outcome: String, prsSeen: Int, enqueued: Int, error: String?
}

enum PRBadge: Equatable {
    case running, chatting, missed, manualReview, needsAction(Int), reviewed, waitingSettle
}

enum DraftAction: Hashable { case post, pending, edit, drop, chat, recheck }

/// `us health --json` (engine src/cli/health.mjs). No run counts by design.
struct USHealth: Equatable {
    struct Failed: Equatable, Identifiable { var runId: Int64, pr: String, error: String?, at: Double; var id: Int64 { runId } }
    struct Stuck: Equatable, Identifiable { var runId: Int64, pr: String, startedAt: Double; var id: Int64 { runId } }
    struct Skill: Equatable, Identifiable { var skill: String, posted: Int, edited: Int, dropped: Int, editDropRate: Double; var id: String { skill } }
    struct Tick: Equatable { var at: Double, outcome: String, error: String? }
    var failedRuns: [Failed] = [], stuckRuns: [Stuck] = [], perSkill: [Skill] = []
    var lastTick: Tick?
    var warnings: Int { failedRuns.count + stuckRuns.count }

    static func parse(_ json: String) -> USHealth? {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return nil }
        func num(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? 0 }
        let arr = { (k: String) in o[k] as? [[String: Any]] ?? [] }
        var h = USHealth()
        h.failedRuns = arr("failedRuns").map { Failed(runId: Int64(num($0["runId"])), pr: $0["pr"] as? String ?? "", error: $0["error"] as? String, at: num($0["at"])) }
        h.stuckRuns = arr("stuckRuns").map { Stuck(runId: Int64(num($0["runId"])), pr: $0["pr"] as? String ?? "", startedAt: num($0["startedAt"])) }
        h.perSkill = arr("perSkill").map { Skill(skill: $0["skill"] as? String ?? "", posted: Int(num($0["posted"])), edited: Int(num($0["edited"])), dropped: Int(num($0["dropped"])), editDropRate: num($0["editDropRate"])) }
        if let t = o["lastTick"] as? [String: Any] { h.lastTick = Tick(at: num(t["at"]), outcome: t["outcome"] as? String ?? "", error: t["error"] as? String) }
        return h
    }
}

enum USLoadResult {
    case missing, failed(String), ok(USSnapshot)
}

struct USLoadError: Error { var message: String }

struct USSnapshot {
    var us: [USRow] = []
    var prsByUS: [String: [PRRow]] = [:]
    var runsByPR: [Int64: [RunRow]] = [:]      // newest first
    var draftsByPR: [Int64: [DraftRow]] = [:]
    var proposalsByUS: [String: [ProposalRow]] = [:]
    var pollingOn = false
    var lastTick: TickRow?
}

enum USReviewLogic {
    /// Stopped group = stopped/auto-stopped, newest stop first. Dismissed rows stay here; dismissing only hides the reopened banner.
    static func groupUS(_ rows: [USRow]) -> (active: [USRow], stopped: [USRow]) {
        let isStopped = { (r: USRow) in r.state == "stopped" || r.state == "auto-stopped" }
        let active = rows.filter { !isStopped($0) }
        let stopped = rows.filter { isStopped($0) }
            .sorted { ($0.stoppedAt ?? 0) > ($1.stoppedAt ?? 0) }
        return (active, stopped)
    }

    static let terminalNotified: Set<String> = ["ok", "failed"]

    /// Runs that turned `ok`/`failed` between two snapshots' runs. A run absent from `old` counts as not finished yet.
    static func newlyFinished(_ old: [RunRow], _ new: [RunRow]) -> [RunRow] {
        let before = Dictionary(old.map { ($0.id, $0.status) }, uniquingKeysWith: { a, _ in a })
        return new.filter { terminalNotified.contains($0.status) && before[$0.id] != $0.status }.sorted { $0.id < $1.id }
    }

    /// Open drafts of followed (active) US only: drafts of stopped US are not reachable in the UI (sidebar badge).
    static func openDraftCount(_ s: USSnapshot) -> Int {
        let active = Set(groupUS(s.us).active.map(\.key))
        return s.draftsByPR.values.reduce(0) { $0 + $1.filter { $0.status == "open" && active.contains($0.usKey) }.count }
    }

    /// Cheap digest of everything `us health` reports on (runs, draft outcomes, last tick). Equal digests mean a health refresh would show the same thing.
    static func healthFingerprint(_ s: USSnapshot) -> String {
        let runs = s.runsByPR.values.flatMap { $0 }.sorted { $0.id < $1.id }
            .map { "\($0.id):\($0.status):\($0.startedAt ?? 0):\($0.finishedAt ?? 0)" }.joined(separator: ",")
        let drafts = s.draftsByPR.values.flatMap { $0 }.sorted { $0.id < $1.id }
            .map { "\($0.id):\($0.status):\($0.edited)" }.joined(separator: ",")
        let tick = s.lastTick.map { "\($0.at):\($0.outcome):\($0.error ?? "")" } ?? "-"
        return "\(runs)|\(drafts)|\(tick)"
    }

    enum HealthStep: Equatable { case refresh, skip, deferred }

    /// `us health` itself touches the db's -wal/-shm, which wakes the watcher; refreshing only on a changed fingerprint breaks that loop.
    /// A change that lands while a refresh is in flight is deferred, not dropped.
    static func healthStep(current: String, lastRequested: String?, busy: Bool) -> HealthStep {
        if current == lastRequested { return .skip }
        return busy ? .deferred : .refresh
    }

    /// `<repo>#<n>` with the org prefix dropped, as the engine prints it.
    static func prLabel(_ pr: PRRow) -> String { "\(pr.repo.split(separator: "/").last.map(String.init) ?? pr.repo)#\(pr.number)" }

    /// `runs` are the PR's runs (any order); `drafts` the PR's drafts. Only open drafts need a decision.
    static func prBadge(_ pr: PRRow, runs: [RunRow], drafts: [DraftRow]) -> PRBadge {
        if runs.contains(where: { $0.status == "running" || $0.status == "queued" }) { return .running }
        if pr.chatSession != nil { return .chatting }
        if pr.missedAt != nil { return .missed }
        if pr.manualReviewSha == pr.headSha && pr.reviewedSha != pr.headSha { return .manualReview }
        let open = drafts.filter { $0.status == "open" }.count
        if open > 0 { return .needsAction(open) }
        if pr.reviewedSha == pr.headSha { return .reviewed }
        return .waitingSettle
    }

    /// An open Warp chat never blocks these: the chat and DevHub may both act, and the engine rejects a draft already decided on the other side.
    /// Stale drafts only offer Recheck/Chat/Drop (Post and Pending are shown disabled by the UI).
    static func draftActions(_ draft: DraftRow) -> Set<DraftAction> {
        switch draft.status {
        case "open": return [.post, .pending, .edit, .drop, .chat]
        case "stale": return [.recheck, .drop, .chat]
        default: return []
        }
    }
}

@MainActor
final class USReviewStore: ObservableObject {
    @Published var snapshot = USSnapshot()
    @Published var engineInstalled = false
    @Published var lastError: String?
    @Published var health: USHealth?

    private var knownRuns: [RunRow]?   // nil until the first successful load, so the initial load never notifies
    private let notify: (String, String, [String: String]) -> Void
    private var healthBusy = false
    private var healthDirty = false
    private var healthFingerprint: String?
    private let refreshesHealth: Bool

    static let emptyMessage = "Chưa cài engine — chạy `us-review/bin/install.sh`"
    nonisolated static var defaultPath: String { Store.dir.appendingPathComponent("us-review.sqlite").path }

    private let path: String
    private var watchers: [String: DispatchSourceFileSystemObject] = [:]
    private var pending: DispatchWorkItem?
    private var dirWatcher: DispatchSourceFileSystemObject?

    init(path: String = USReviewStore.defaultPath, refreshesHealth: Bool = true, notify: @escaping (String, String, [String: String]) -> Void = { title, body, extra in
        Notifier.post(title, body, tab: .usReview, profile: nil, extra: extra)
    }) {
        self.path = path
        self.notify = notify
        self.refreshesHealth = refreshesHealth
        arm()
        reload()
    }

    var groups: (active: [USRow], stopped: [USRow]) { USReviewLogic.groupUS(snapshot.us) }

    func reload() {
        arm()
        switch Self.read(path: path) {
        case .ok(let s):
            let all = s.runsByPR.values.flatMap { $0 }
            if let old = knownRuns { USReviewLogic.newlyFinished(old, all).forEach { announce($0, in: s) } }
            knownRuns = all
            snapshot = s; engineInstalled = true; lastError = nil
            refreshHealth(fingerprint: USReviewLogic.healthFingerprint(s))
        case .missing: snapshot = USSnapshot(); engineInstalled = false; lastError = nil
        case .failed(let m): engineInstalled = true; lastError = m   // db file exists but is unreadable, so it is installed; keep the previous snapshot; a transient lock/read error must not look like "not installed"
        }
    }

    private func announce(_ run: RunRow, in s: USSnapshot) {
        guard let pr = s.prsByUS[run.usKey]?.first(where: { $0.id == run.prId }) else { return }
        let label = USReviewLogic.prLabel(pr)
        let info = ["us": run.usKey, "pr": label]
        if run.status == "failed" {
            notify("Review thất bại", "\(run.usKey) · \(label)", info)
        } else {
            let k = s.draftsByPR[run.prId]?.filter { $0.runId == run.id }.count ?? 0
            notify("\(run.usKey) · \(label)", "\(k) draft", info)
        }
    }

    /// Explicit refresh (Health sheet opened): always runs, since the user asked for current data.
    func refreshHealth() {
        healthFingerprint = nil
        refreshHealth(fingerprint: USReviewLogic.healthFingerprint(snapshot))
    }

    /// Called after each successful reload; runs `us health` only when the snapshot changed in a way health can show.
    func refreshHealth(fingerprint: String) {
        guard refreshesHealth else { return }
        switch USReviewLogic.healthStep(current: fingerprint, lastRequested: healthFingerprint, busy: healthBusy) {
        case .skip: return
        case .deferred: healthDirty = true; return
        case .refresh: break
        }
        healthFingerprint = fingerprint
        healthBusy = true
        Task { @MainActor in
            let r = await USReviewCLI.run(["health", "--json"])
            healthBusy = false
            if r.ok, let h = USHealth.parse(r.stdout) { health = h }
            if healthDirty { healthDirty = false; reload() }
        }
    }

    // Watch the db and its WAL (the engine writes mostly to the WAL); re-arm when a file is replaced or appears later.
    private func arm() {
        for p in [path, path + "-wal"] where watchers[p] == nil { watchFile(p) }
        if dirWatcher == nil { watchDir() }
    }

    private func schedule() {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.reload() }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
    }

    private func watchFile(_ p: String) {
        let fd = open(p, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .attrib, .delete, .rename], queue: .main)
        src.setEventHandler { [weak self, weak src] in
            if let src, src.data.contains(.delete) || src.data.contains(.rename) {
                src.cancel()
                self?.watchers[p] = nil
            }
            self?.schedule()
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        watchers[p] = src
    }

    private func watchDir() {
        let dir = (path as NSString).deletingLastPathComponent
        let fd = open(dir, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write], queue: .main)
        // The dir also holds unrelated files (clipboard.sqlite, health's own -wal/-shm churn); only a db/-wal that appeared unwatched matters.
        src.setEventHandler { [weak self] in
            guard let self else { return }
            if [self.path, self.path + "-wal"].contains(where: { self.watchers[$0] == nil && FileManager.default.fileExists(atPath: $0) }) { self.schedule() }
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        dirWatcher = src
    }

    deinit {
        watchers.values.forEach { $0.cancel() }
        dirWatcher?.cancel()
    }

    // MARK: read-only loading

    /// nil when the file is missing or can't be read.
    nonisolated static func load(path: String) -> USSnapshot? {
        if case .ok(let s) = read(path: path) { return s }
        return nil
    }

    nonisolated static func read(path: String) -> USLoadResult {
        guard FileManager.default.fileExists(atPath: path) else { return .missing }
        let first = readOnce(path, flags: SQLITE_OPEN_READONLY)
        // The engine's db is WAL. While it is idle there is no -wal/-shm, and a read-only connection cannot create -shm,
        // so the open fails. With no (or an empty) -wal every page is in the main file, so it is safe to read it as immutable.
        // immutable ignores the -wal, so it is never used while the engine has uncheckpointed writes there.
        if case .failed = first, walIsEmpty(path) {
            let uri = "file:" + (path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path) + "?immutable=1"
            let retry = readOnce(uri, flags: SQLITE_OPEN_READONLY | SQLITE_OPEN_URI)
            // immutable takes no locks: if the engine started writing during the read, the snapshot may be torn.
            if case .ok = retry, walIsEmpty(path) { return retry }
            if !walIsEmpty(path) { return readOnce(path, flags: SQLITE_OPEN_READONLY) }
        }
        return first
    }

    nonisolated private static func walIsEmpty(_ path: String) -> Bool {
        let size = (try? FileManager.default.attributesOfItem(atPath: path + "-wal"))?[.size] as? Int
        return (size ?? 0) == 0
    }

    nonisolated private static func readOnce(_ path: String, flags: Int32) -> USLoadResult {
        var db: OpaquePointer?
        guard sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK else {
            let m = db.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            sqlite3_close(db); return .failed(m)
        }
        defer { sqlite3_close(db) }
        do { return .ok(try snapshot(db)) } catch let e as USLoadError { return .failed(e.message) } catch { return .failed("\(error)") }
    }

    nonisolated private static func snapshot(_ db: OpaquePointer?) throws -> USSnapshot {
        sqlite3_busy_timeout(db, 2000)
        var s = USSnapshot()
        let us = try query(db, "SELECT key,title,state,jira_status,added_at,stopped_at,reopened_at,dismissed_at FROM us ORDER BY added_at DESC", { st in
            USRow(key: txt(st, 0), title: txt(st, 1), state: txt(st, 2), jiraStatus: txt(st, 3), addedAt: sqlite3_column_double(st, 4),
                  stoppedAt: dbl(st, 5), reopenedAt: dbl(st, 6), dismissedAt: dbl(st, 7))
        })
        s.us = us

        // manual_review_sha arrived in engine schema v3; an older db reads NULL.
        let hasManual = ((try? query(db, "SELECT 1 FROM pragma_table_info('prs') WHERE name='manual_review_sha'", { _ in true })) ?? []).isEmpty == false
        let prs = try query(db, """
            SELECT pu.us_key,p.id,p.repo,p.number,p.title,p.url,p.head_ref,p.head_sha,p.is_draft,p.state,p.last_push_at,p.reviewed_sha,p.chat_session,pu.link,pu.missed_at,\(hasManual ? "p.manual_review_sha" : "NULL")
            FROM pr_us pu JOIN prs p ON p.id = pu.pr_id ORDER BY p.last_push_at DESC
            """, { st in
            (txt(st, 0), PRRow(id: sqlite3_column_int64(st, 1), repo: txt(st, 2), number: Int(sqlite3_column_int64(st, 3)), title: txt(st, 4), url: txt(st, 5),
                               headRef: txt(st, 6), headSha: txt(st, 7), isDraft: sqlite3_column_int(st, 8) != 0, state: txt(st, 9),
                               lastPushAt: sqlite3_column_double(st, 10), reviewedSha: optTxt(st, 11), chatSession: optTxt(st, 12),
                               link: txt(st, 13), missedAt: dbl(st, 14), manualReviewSha: optTxt(st, 15)))
        })
        for (k, p) in prs { s.prsByUS[k, default: []].append(p) }

        let runs = try query(db, "SELECT id,us_key,pr_id,trigger,mode,head_sha,status,attempts,queued_at,started_at,finished_at,error FROM runs ORDER BY id DESC", { st in
            RunRow(id: sqlite3_column_int64(st, 0), usKey: txt(st, 1), prId: sqlite3_column_int64(st, 2), trigger: txt(st, 3), mode: txt(st, 4), headSha: txt(st, 5),
                   status: txt(st, 6), attempts: Int(sqlite3_column_int(st, 7)), queuedAt: sqlite3_column_double(st, 8),
                   startedAt: dbl(st, 9), finishedAt: dbl(st, 10), error: optTxt(st, 11))
        })
        for r in runs { s.runsByPR[r.prId, default: []].append(r) }

        // body_vi arrived in engine schema v2; an older db has no such column, so read NULL instead of failing.
        let hasVi = ((try? query(db, "SELECT 1 FROM pragma_table_info('drafts') WHERE name='body_vi'", { _ in true })) ?? []).isEmpty == false
        let drafts = try query(db, """
            SELECT id,run_id,us_key,pr_id,kind,severity,path,line,line_text,body,skill,head_sha,status,edited,updated_after_chat,github_url,created_at,\(hasVi ? "body_vi" : "NULL")
            FROM drafts ORDER BY id
            """, { st in
            DraftRow(id: sqlite3_column_int64(st, 0), runId: sqlite3_column_int64(st, 1), usKey: txt(st, 2), prId: sqlite3_column_int64(st, 3), kind: txt(st, 4),
                     severity: txt(st, 5), path: optTxt(st, 6), line: sqlite3_column_type(st, 7) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(st, 7)),
                     lineText: optTxt(st, 8), body: txt(st, 9), skill: txt(st, 10), headSha: txt(st, 11), status: txt(st, 12),
                     edited: sqlite3_column_int(st, 13) != 0, updatedAfterChat: sqlite3_column_int(st, 14) != 0, githubUrl: optTxt(st, 15),
                     createdAt: sqlite3_column_double(st, 16), bodyVi: optTxt(st, 17))
        })
        for d in drafts { s.draftsByPR[d.prId, default: []].append(d) }

        let props = try query(db, "SELECT id,us_key,section,text,status,created_at FROM proposals WHERE status='open' ORDER BY id", { st in
            ProposalRow(id: sqlite3_column_int64(st, 0), usKey: txt(st, 1), section: txt(st, 2), text: txt(st, 3), status: txt(st, 4), createdAt: sqlite3_column_double(st, 5))
        })
        for p in props { s.proposalsByUS[p.usKey, default: []].append(p) }

        s.pollingOn = try query(db, "SELECT value FROM kv WHERE key='polling'", { txt($0, 0) }).first == "on"
        s.lastTick = try query(db, "SELECT at,outcome,prs_seen,enqueued,error FROM tick_log ORDER BY id DESC LIMIT 1", { st in
            TickRow(at: sqlite3_column_double(st, 0), outcome: txt(st, 1), prsSeen: Int(sqlite3_column_int(st, 2)), enqueued: Int(sqlite3_column_int(st, 3)), error: optTxt(st, 4))
        }).first
        return s
    }

    nonisolated private static func query<T>(_ db: OpaquePointer?, _ sql: String, _ row: (OpaquePointer?) -> T) throws -> [T] {
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { throw USLoadError(message: String(cString: sqlite3_errmsg(db))) }
        defer { sqlite3_finalize(st) }
        var out: [T] = []
        var rc = sqlite3_step(st)
        while rc == SQLITE_ROW { out.append(row(st)); rc = sqlite3_step(st) }
        guard rc == SQLITE_DONE else { throw USLoadError(message: String(cString: sqlite3_errmsg(db))) }
        return out
    }

    nonisolated private static func txt(_ st: OpaquePointer?, _ i: Int32) -> String {
        sqlite3_column_text(st, i).map { String(cString: $0) } ?? ""
    }
    nonisolated private static func optTxt(_ st: OpaquePointer?, _ i: Int32) -> String? {
        sqlite3_column_type(st, i) == SQLITE_NULL ? nil : txt(st, i)
    }
    nonisolated private static func dbl(_ st: OpaquePointer?, _ i: Int32) -> Double? {
        sqlite3_column_type(st, i) == SQLITE_NULL ? nil : sqlite3_column_double(st, i)
    }
}
