import Foundation
import CryptoKit
import SwiftUI

// MARK: - Model

struct WikiExample: Codable, Hashable { var prompt = "", note = "" }
struct WikiUseCase: Codable, Hashable { var title = "", scenario = "" }
struct WikiInvocation: Codable, Hashable { var slash = "", auto = "", needs: [String] = [] }

// Decoding is lenient on purpose: entries are written by agents, so a missing key must not hide the whole entry.
struct WikiEntry: Codable, Identifiable, Hashable {
    var id: String { name }
    var name = "", tagline = "", category = "Other", summary = ""
    var whenToUse: [String] = [], whenNotToUse: [String] = []
    var useCases: [WikiUseCase] = [], examples: [WikiExample] = []
    var invocation = WikiInvocation()
    var inputs: [String] = [], outputs: [String] = [], steps: [String] = []
    var related: [String] = [], caveats: [String] = [], keywords: [String] = []
    var sourceSha = "", updated = ""

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        func s(_ k: K) -> String { (try? c.decodeIfPresent(String.self, forKey: k)) ?? nil ?? "" }
        func a(_ k: K) -> [String] { (try? c.decodeIfPresent([String].self, forKey: k)) ?? nil ?? [] }
        name = s(.name); tagline = s(.tagline); category = s(.category); summary = s(.summary)
        if category.isEmpty { category = "Other" }
        whenToUse = a(.whenToUse); whenNotToUse = a(.whenNotToUse)
        useCases = (try? c.decodeIfPresent([WikiUseCase].self, forKey: .useCases)) ?? nil ?? []
        examples = (try? c.decodeIfPresent([WikiExample].self, forKey: .examples)) ?? nil ?? []
        invocation = (try? c.decodeIfPresent(WikiInvocation.self, forKey: .invocation)) ?? nil ?? WikiInvocation()
        inputs = a(.inputs); outputs = a(.outputs); steps = a(.steps)
        related = a(.related); caveats = a(.caveats); keywords = a(.keywords)
        sourceSha = s(.sourceSha); updated = s(.updated)
    }
    enum K: String, CodingKey {
        case name, tagline, category, summary, whenToUse, whenNotToUse, useCases, examples, invocation
        case inputs, outputs, steps, related, caveats, keywords, sourceSha, updated
    }
}

extension WikiExample {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        prompt = (try? c.decodeIfPresent(String.self, forKey: .prompt)) ?? nil ?? ""
        note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? nil ?? ""
    }
}
extension WikiUseCase {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? nil ?? ""
        scenario = (try? c.decodeIfPresent(String.self, forKey: .scenario)) ?? nil ?? ""
    }
}
extension WikiInvocation {
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        slash = (try? c.decodeIfPresent(String.self, forKey: .slash)) ?? nil ?? ""
        auto = (try? c.decodeIfPresent(String.self, forKey: .auto)) ?? nil ?? ""
        needs = (try? c.decodeIfPresent([String].self, forKey: .needs)) ?? nil ?? []
    }
}

let wikiCategories = [
    "Planning & Spec", "Code Quality & Review", "Testing & Debugging", "Git & Delivery", "Jira & Workflow",
    "Google Cloud", "Data & Databases", "AI & Agents", "Observability & Ops", "Docs & Writing",
    "Design & Frontend", "Security & Compliance", "Productivity & Meta", "Other",
]

func categoryColor(_ c: String) -> Color {
    switch c {
    case "Planning & Spec": return .blue
    case "Code Quality & Review": return .indigo
    case "Testing & Debugging": return .red
    case "Git & Delivery": return .orange
    case "Jira & Workflow": return .teal
    case "Google Cloud": return .cyan
    case "Data & Databases": return .mint
    case "AI & Agents": return .purple
    case "Observability & Ops": return .yellow
    case "Docs & Writing": return .brown
    case "Design & Frontend": return .pink
    case "Security & Compliance": return .green
    default: return .gray
    }
}

// MARK: - Installed skills (the source of truth for "does the wiki need an update?")

struct InstalledSkill: Hashable {
    let name: String
    let path: String // real path of SKILL.md
    let sha: String
    let description: String
}

enum SkillCatalog {
    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    static func roots() -> [URL] {
        var r = [".copilot/skills", ".agents/skills", ".claude/skills"].map { home.appendingPathComponent($0) }
        // Extra project-level skill folders (one path per line in skill-wiki/roots.txt).
        if let t = try? String(contentsOf: WikiFiles.dir.appendingPathComponent("roots.txt"), encoding: .utf8) {
            r += t.split(separator: "\n").map { URL(fileURLWithPath: String($0).trimmingCharacters(in: .whitespaces)) }
        }
        return r
    }

    static func sha(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    static func frontmatter(_ text: String, _ key: String) -> String {
        guard text.hasPrefix("---"), let end = text.range(of: "\n---", range: text.index(text.startIndex, offsetBy: 3)..<text.endIndex) else { return "" }
        let block = text[text.startIndex..<end.lowerBound]
        for (i, line) in block.split(separator: "\n", omittingEmptySubsequences: false).enumerated() where line.hasPrefix(key + ":") {
            var v = line.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
            if v == ">" || v == "|" || v == ">-" || v == "|-" {
                let rest = block.split(separator: "\n", omittingEmptySubsequences: false).dropFirst(i + 1)
                v = rest.prefix { $0.hasPrefix(" ") || $0.isEmpty }.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
            }
            return v.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        }
        return ""
    }

    static func scan(roots: [URL]? = nil) -> [InstalledSkill] {
        let fm = FileManager.default
        var files: [URL] = []
        for r in roots ?? Self.roots() {
            for n in (try? fm.contentsOfDirectory(atPath: r.path)) ?? [] where !n.hasPrefix(".") {
                let f = r.appendingPathComponent(n).appendingPathComponent("SKILL.md")
                if fm.fileExists(atPath: f.path) { files.append(f) }
            }
        }
        if roots == nil, let en = fm.enumerator(at: home.appendingPathComponent(".copilot/installed-plugins"), includingPropertiesForKeys: nil) {
            for case let u as URL in en where u.lastPathComponent == "SKILL.md" { files.append(u) }
        }
        var out: [String: InstalledSkill] = [:]
        for f in files {
            let real = f.resolvingSymlinksInPath()
            guard let data = try? Data(contentsOf: real) else { continue }
            let text = String(decoding: data, as: UTF8.self)
            var name = frontmatter(text, "name")
            if name.isEmpty { name = real.deletingLastPathComponent().lastPathComponent }
            if out[name] == nil {
                out[name] = InstalledSkill(name: name, path: real.path, sha: sha(data), description: frontmatter(text, "description"))
            }
        }
        return out.values.sorted { $0.name < $1.name }
    }
}

// MARK: - Files (one JSON per skill in Application Support/DevHub/skill-wiki)

enum WikiFiles {
    static var dir: URL = {
        let d = ProcessInfo.processInfo.environment["DEVHUB_WIKI_DIR"].map { URL(fileURLWithPath: $0) }
            ?? Store.dir.appendingPathComponent("skill-wiki")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    static func url(_ name: String) -> URL {
        let safe = name.replacingOccurrences(of: "/", with: "_")
        return dir.appendingPathComponent(safe + ".json")
    }

    static func loadAll() -> [WikiEntry] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return names.filter { $0.hasSuffix(".json") }.compactMap { n in
            guard let d = try? Data(contentsOf: dir.appendingPathComponent(n)),
                  let e = try? JSONDecoder().decode(WikiEntry.self, from: d), !e.name.isEmpty else { return nil }
            return e
        }.sorted { $0.name < $1.name }
    }

    static func save(_ e: WikiEntry) throws {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try enc.encode(e).write(to: url(e.name), options: .atomic)
    }
}

enum WikiStatus { case current, outdated, missing, removed }

func wikiStatus(_ name: String, entries: [String: WikiEntry], installed: [String: InstalledSkill]) -> WikiStatus {
    switch (entries[name], installed[name]) {
    case (nil, _): return .missing
    case (_?, nil): return .removed
    case let (e?, i?): return e.sourceSha == i.sha ? .current : .outdated
    }
}

// MARK: - Search (pure, tested)

struct WikiHit: Identifiable {
    var id: String { entry.name }
    let entry: WikiEntry
    let score: Int
    let snippet: String // the use case / situation that matched, when the name or tagline did not explain the hit
}

func wikiFold(_ s: String) -> String {
    s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).replacingOccurrences(of: "đ", with: "d")
}

// Every word must match somewhere. Name and keywords weigh most, scenarios and examples least.
func wikiSearch(_ entries: [WikiEntry], query: String) -> [WikiHit] {
    let words = wikiFold(query).split(separator: " ").map(String.init)
    guard !words.isEmpty else { return entries.map { WikiHit(entry: $0, score: 0, snippet: "") } }
    var hits: [WikiHit] = []
    for e in entries {
        var fields: [(w: Int, text: String, show: Bool)] = [
            (10, wikiFold(e.name), false), (4, wikiFold(e.tagline), false), (3, wikiFold(e.category), false),
            (2, wikiFold(e.summary), false),
        ]
        fields += e.keywords.map { (6, wikiFold($0), false) }
        fields += e.useCases.map { (4, wikiFold($0.title), true) }
        fields += e.useCases.map { (2, wikiFold($0.scenario), true) }
        fields += e.whenToUse.map { (3, wikiFold($0), true) }
        fields += e.examples.map { (2, wikiFold($0.prompt), true) }
        fields += e.related.map { (1, wikiFold($0), false) }
        var score = 0
        var ok = true
        for w in words {
            let best = fields.filter { $0.text.contains(w) }.map(\.w).max()
            if let best { score += best } else { ok = false; break }
        }
        guard ok else { continue }
        if wikiFold(e.name) == words.joined(separator: " ") { score += 20 }
        var snippet = ""
        let plain = (wikiFold(e.name) + wikiFold(e.tagline))
        if !words.allSatisfy({ plain.contains($0) }) {
            let shown: [String] = e.useCases.map { $0.title + " – " + $0.scenario } + e.whenToUse + e.examples.map(\.prompt)
            snippet = shown.first { s in let f = wikiFold(s); return words.contains { f.contains($0) } } ?? ""
        }
        hits.append(WikiHit(entry: e, score: score, snippet: snippet))
    }
    return hits.sorted { ($0.score, $1.entry.name) > ($1.score, $0.entry.name) }
}

// MARK: - Store

@MainActor
final class SkillWikiStore: ObservableObject {
    static let shared = SkillWikiStore()
    @Published var entries: [String: WikiEntry] = [:]
    @Published var installed: [String: InstalledSkill] = [:]
    @Published var loading = false

    func refresh() {
        guard !loading else { return }
        loading = true
        DispatchQueue.global(qos: .utility).async {
            let e = WikiFiles.loadAll()
            let i = SkillCatalog.scan()
            Task { @MainActor in
                self.entries = Dictionary(e.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
                self.installed = Dictionary(i.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
                self.loading = false
            }
        }
    }

    func status(_ name: String) -> WikiStatus { wikiStatus(name, entries: entries, installed: installed) }
    var allNames: [String] { Set(entries.keys).union(installed.keys).sorted() }
    func count(_ s: WikiStatus) -> Int { allNames.filter { status($0) == s }.count }
}

// MARK: - CLI: `devhub-wiki status | stamp <name...> | where`

enum WikiCLI {
    static let usage = """
    devhub-wiki: keeps the Skills wiki in sync with the installed skills.
      status              list skills with no wiki entry (missing) or whose SKILL.md changed since the entry was written (outdated)
      stamp <name...>     record the current SKILL.md hash on the entry, after you wrote or revised it
      path <name>         print the SKILL.md path and the wiki entry path of a skill
      where               print the wiki folder (one <skill-name>.json per skill; schema in WikiEntry)
    """

    static func runIfRequested(_ argv: [String]) -> Int32? {
        guard argv.count >= 2, argv[1] == "--wiki" else { return nil }
        let args = Array(argv.dropFirst(2))
        let installed = SkillCatalog.scan()
        let byName = Dictionary(installed.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        let entries = Dictionary(WikiFiles.loadAll().map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        switch args.first ?? "help" {
        case "where":
            print(WikiFiles.dir.path)
        case "path":
            guard args.count == 2 else { return fail("usage: devhub-wiki path <name>") }
            guard let s = byName[args[1]] else { return fail("skill not installed: \(args[1])") }
            print("skill: \(s.path)\nentry: \(WikiFiles.url(s.name).path)")
        case "status":
            let st = installed.map { ($0.name, wikiStatus($0.name, entries: entries, installed: byName)) }
            let missing = st.filter { $0.1 == .missing }.map(\.0), outdated = st.filter { $0.1 == .outdated }.map(\.0)
            print("installed \(installed.count) · documented \(entries.count) · missing \(missing.count) · outdated \(outdated.count)")
            if !missing.isEmpty { print("missing:\n  " + missing.joined(separator: "\n  ")) }
            if !outdated.isEmpty { print("outdated:\n  " + outdated.joined(separator: "\n  ")) }
        case "stamp":
            guard args.count >= 2 else { return fail("usage: devhub-wiki stamp <name...>") }
            for n in args.dropFirst() {
                guard let s = byName[n] else { return fail("skill not installed: \(n)") }
                guard var e = entries[n] else { return fail("no wiki entry yet: write \(WikiFiles.url(n).path) first") }
                if e.useCases.isEmpty || e.examples.isEmpty { return fail("\(n): entry needs at least one useCase and one example") }
                e.sourceSha = s.sha
                e.updated = ISO8601DateFormatter().string(from: Date())
                do { try WikiFiles.save(e) } catch { return fail("\(n): \(error)") }
                print("stamped \(n)")
            }
        default:
            print(usage)
        }
        return 0
    }

    private static func fail(_ m: String) -> Int32 {
        FileHandle.standardError.write(Data("error: \(m)\n".utf8)); return 1
    }
}
