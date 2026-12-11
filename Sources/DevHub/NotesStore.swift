import Foundation
import SQLite3

struct NoteHit: Identifiable, Hashable {
    var id: String { path }
    let path: String
    let title: String
    let snippet: String
    var tags: [String] = []
}

@MainActor
final class NotesStore: ObservableObject {
    @Published var folder: String = UserDefaults.standard.string(forKey: "notesFolder") ?? ""
    @Published var all: [NoteHit] = []
    private var db: OpaquePointer?
    private var timer: Timer?

    /// Set when the last scan stopped early (folder too big) so the UI can tell the user.
    @Published var scanWarning: String?
    /// When false only .md files directly inside the folder are indexed.
    @Published var includeSubfolders: Bool = UserDefaults.standard.object(forKey: "notesIncludeSubfolders") as? Bool ?? true
    @Published var scanning = false
    private var generation = 0
    private var pending = false
    private var lastScanSeconds: Double = 0
    private var lastScanAt = Date.distantPast

    init() {
        let path = Store.dir.appendingPathComponent("notes.sqlite").path
        sqlite3_open(path, &db)
        exec("CREATE VIRTUAL TABLE IF NOT EXISTS notes_fts USING fts5(path UNINDEXED, mtime UNINDEXED, title, tags, body, tokenize='unicode61 remove_diacritics 2')")
        reloadAll()
        scan()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.periodicScan() }
        }
    }

    /// Slow folders are rescanned less often so the disk is not walked back to back.
    private func periodicScan() {
        let gap = max(3, lastScanSeconds * 10)
        if Date().timeIntervalSince(lastScanAt) >= gap { scan() }
    }

    func setIncludeSubfolders(_ on: Bool) {
        includeSubfolders = on
        UserDefaults.standard.set(on, forKey: "notesIncludeSubfolders")
        setFolder(folder)
    }

    func setFolder(_ f: String) {
        folder = f
        UserDefaults.standard.set(f, forKey: "notesFolder")
        generation += 1 // drop the result of a walk still running on the old folder
        scanWarning = nil
        exec("DELETE FROM notes_fts")
        all = []
        scan()
    }

    /// Creates an empty note in the notes folder and returns its path.
    func createNote(named name: String) -> String? {
        guard !folder.isEmpty else { return nil }
        var base = name.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-")
        if base.isEmpty { base = "Untitled" }
        if base.lowercased().hasSuffix(".md") { base = String(base.dropLast(3)) }
        var url = URL(fileURLWithPath: folder).appendingPathComponent(base + ".md")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = URL(fileURLWithPath: folder).appendingPathComponent("\(base) \(n).md")
            n += 1
        }
        do { try "# \(base)\n\n".write(to: url, atomically: true, encoding: .utf8) } catch { return nil }
        scan()
        return url.path
    }

    /// Copies .md files (or folders of them) into the notes folder.
    @discardableResult
    func importFiles(_ urls: [URL]) -> [String] {
        guard !folder.isEmpty else { return [] }
        let fm = FileManager.default
        var added: [String] = []
        func copy(_ src: URL) {
            var dest = URL(fileURLWithPath: folder).appendingPathComponent(src.lastPathComponent)
            if src.deletingLastPathComponent().path == folder { added.append(src.path); return }
            var n = 2
            while fm.fileExists(atPath: dest.path) {
                dest = URL(fileURLWithPath: folder).appendingPathComponent("\(src.deletingPathExtension().lastPathComponent) \(n).md")
                n += 1
            }
            if (try? fm.copyItem(at: src, to: dest)) != nil { added.append(dest.path) }
        }
        for u in urls {
            var isDir: ObjCBool = false
            fm.fileExists(atPath: u.path, isDirectory: &isDir)
            if isDir.boolValue {
                for case let f as URL in fm.enumerator(at: u, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) ?? NSEnumerator() where f.pathExtension.lowercased() == "md" { copy(f) }
            } else if u.pathExtension.lowercased() == "md" || u.pathExtension.lowercased() == "markdown" { copy(u) }
        }
        scan()
        return added
    }

    @discardableResult
    private func exec(_ sql: String) -> Bool { sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK }

    /// Incremental re-index: only files whose mtime changed are rewritten. Source files stay where they are.
    /// The folder walk and file reads run off the main thread; only the SQLite writes happen here.
    func scan() {
        guard !folder.isEmpty else { all = []; scanWarning = nil; return }
        if scanning { pending = true; return }
        scanning = true
        generation += 1
        let gen = generation, root = folder, deep = includeSubfolders
        var indexed: [String: Double] = [:]
        query("SELECT path, mtime FROM notes_fts") { st in
            indexed[Self.text(st, 0)] = Double(Self.text(st, 1)) ?? 0
        }
        let started = Date()
        Task.detached(priority: .utility) {
            let r = Self.walk(root, indexed: indexed, recursive: deep)
            await MainActor.run { self.apply(r, gen: gen, indexed: indexed, started: started) }
        }
    }

    private func apply(_ r: WalkResult, gen: Int, indexed: [String: Double], started: Date) {
        scanning = false
        lastScanAt = Date()
        lastScanSeconds = lastScanAt.timeIntervalSince(started)
        defer { if pending { pending = false; scan() } }
        guard gen == generation else { return }
        scanWarning = r.warning
        var changed = false
        exec("BEGIN")
        for f in r.changed {
            changed = true
            run("DELETE FROM notes_fts WHERE path = ?", [f.path])
            run("INSERT INTO notes_fts(path, mtime, title, tags, body) VALUES (?,?,?,?,?)",
                [f.path, String(f.mtime), Self.title(f.body, f.path), Self.tags(f.body).joined(separator: " "), f.body])
        }
        // A capped walk did not see every file, so it must not delete the ones it missed.
        if r.complete {
            for path in indexed.keys where r.found[path] == nil {
                changed = true
                run("DELETE FROM notes_fts WHERE path = ?", [path])
            }
        }
        exec("COMMIT")
        if changed || all.isEmpty { reloadAll() }
    }

    struct WalkFile: Sendable { let path: String; let mtime: Double; let body: String }
    struct WalkResult: Sendable {
        var found: [String: Double] = [:]
        var changed: [WalkFile] = []
        var complete = true
        var warning: String?
    }

    /// Folders that hold generated or third-party files, never personal notes.
    nonisolated static let skippedDirs: Set<String> = [
        "node_modules", "build", "dist", "out", "target", "vendor", "Pods", "DerivedData",
        "venv", "__pycache__", "coverage", "Library", "bower_components", "site-packages",
    ]
    nonisolated static let maxNotes = 3000
    nonisolated static let maxEntries = 150_000

    nonisolated static func walk(_ root: String, indexed: [String: Double], recursive: Bool = true,
                                 maxNotes: Int = maxNotes, maxEntries: Int = maxEntries) -> WalkResult {
        var r = WalkResult()
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey]
        guard let en = FileManager.default.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: keys,
                                                      options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return r }
        var seen = 0
        for case let url as URL in en {
            seen += 1
            if seen > maxEntries || r.found.count >= maxNotes {
                r.complete = false
                r.warning = "Notes folder is too large: stopped after \(r.found.count) notes / \(seen - 1) files. Pick a smaller folder that only holds notes."
                break
            }
            let v = try? url.resourceValues(forKeys: Set(keys))
            if v?.isDirectory == true {
                if !recursive || skippedDirs.contains(url.lastPathComponent) { en.skipDescendants() }
                continue
            }
            guard url.pathExtension.lowercased() == "md" else { continue }
            let m = v?.contentModificationDate?.timeIntervalSince1970 ?? 0
            r.found[url.path] = m
            if indexed[url.path] != m, let body = try? String(contentsOfFile: url.path, encoding: .utf8) {
                r.changed.append(WalkFile(path: url.path, mtime: m, body: body))
            }
        }
        return r
    }

    private func reloadAll() {
        var out: [NoteHit] = []
        query("SELECT path, title, tags FROM notes_fts ORDER BY title COLLATE NOCASE") { st in
            out.append(NoteHit(path: Self.text(st, 0), title: Self.text(st, 1), snippet: "",
                               tags: Self.text(st, 2).split(separator: " ").map(String.init)))
        }
        all = out
    }

    func search(_ q: String) -> [NoteHit] {
        let tokens = q.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "_" }).map { "\"\($0)\"*" }
        guard !tokens.isEmpty else { return all }
        var out: [NoteHit] = []
        let sql = "SELECT path, title, snippet(notes_fts, 4, '[', ']', '…', 14), tags FROM notes_fts WHERE notes_fts MATCH ? ORDER BY rank LIMIT 30"
        query(sql, [tokens.joined(separator: " ")]) { st in
            out.append(NoteHit(path: Self.text(st, 0), title: Self.text(st, 1),
                               snippet: Self.text(st, 2).replacingOccurrences(of: "\n", with: " "),
                               tags: Self.text(st, 3).split(separator: " ").map(String.init)))
        }
        return out
    }

    /// Targets of `[[wiki links]]` in a note body, in order, without duplicates.
    nonisolated static func wikiLinks(_ body: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: "\\[\\[([^\\]|]+)(?:\\|[^\\]]*)?\\]\\]") else { return [] }
        var out: [String] = []
        for m in re.matches(in: body, range: NSRange(body.startIndex..., in: body)) {
            if let r = Range(m.range(at: 1), in: body) {
                let n = body[r].trimmingCharacters(in: .whitespaces)
                if !n.isEmpty, !out.contains(n) { out.append(n) }
            }
        }
        return out
    }

    nonisolated static func wordCount(_ body: String) -> Int {
        body.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
    }

    var allTags: [String] { Array(Set(all.flatMap(\.tags))).sorted() }

    /// Resolves a `[[wiki link]]` target by title or file name.
    func resolve(_ name: String) -> String? {
        let n = name.trimmingCharacters(in: .whitespaces).lowercased()
        return all.first {
            $0.title.lowercased() == n || URL(fileURLWithPath: $0.path).deletingPathExtension().lastPathComponent.lowercased() == n
        }?.path
    }

    /// Notes whose body contains a `[[link]]` pointing at the given note.
    func backlinks(to path: String) -> [NoteHit] {
        guard let me = all.first(where: { $0.path == path }) else { return [] }
        let names = [me.title, URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent].map { $0.lowercased() }
        var out: [NoteHit] = []
        query("SELECT path, title, body FROM notes_fts WHERE path != ?", [path]) { st in
            let body = Self.text(st, 2).lowercased()
            if names.contains(where: { body.contains("[[\($0)]]") || body.contains("[[\($0)|") }) {
                out.append(NoteHit(path: Self.text(st, 0), title: Self.text(st, 1), snippet: ""))
            }
        }
        return out
    }

    // MARK: sqlite helpers

    private func run(_ sql: String, _ args: [String]) {
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(st) }
        for (i, a) in args.enumerated() { sqlite3_bind_text(st, Int32(i + 1), a, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        sqlite3_step(st)
    }

    private func query(_ sql: String, _ args: [String] = [], row: (OpaquePointer?) -> Void) {
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(st) }
        for (i, a) in args.enumerated() { sqlite3_bind_text(st, Int32(i + 1), a, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        while sqlite3_step(st) == SQLITE_ROW { row(st) }
    }

    private static func text(_ st: OpaquePointer?, _ i: Int32) -> String {
        guard let c = sqlite3_column_text(st, i) else { return "" }
        return String(cString: c)
    }

    static func title(_ body: String, _ path: String) -> String {
        for line in body.split(separator: "\n", omittingEmptySubsequences: true).prefix(40) {
            if line.hasPrefix("# ") { return line.dropFirst(2).trimmingCharacters(in: .whitespaces) }
            if line.hasPrefix("title:") { return line.dropFirst(6).trimmingCharacters(in: .whitespaces.union(.init(charactersIn: "\"'"))) }
        }
        return URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    }

    static func tags(_ body: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: "(?<![\\w&])#([A-Za-z][\\w/-]*)") else { return [] }
        let ns = body as NSString
        return Array(Set(re.matches(in: body, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) })).sorted()
    }

    /// Fenced code blocks in a note, for one-click copy.
    static func codeBlocks(_ body: String) -> [(lang: String, code: String)] {
        var out: [(String, String)] = []
        var cur: [String] = []
        var lang = ""
        var inside = false
        for line in body.components(separatedBy: "\n") {
            if line.hasPrefix("```") {
                if inside { out.append((lang, cur.joined(separator: "\n"))); cur = [] } else { lang = String(line.dropFirst(3)) }
                inside.toggle()
            } else if inside { cur.append(line) }
        }
        return out
    }
}
