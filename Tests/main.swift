import SQLite3
import Foundation
import AppKit
import SwiftUI

var failures = 0
func check(_ ok: Bool, _ name: String) {
    if !ok { failures += 1; print("FAIL: \(name)") }
}

func segCodecRoundTrip() {
    for src in ["a\n```js\nx\n```\n\nb", "```\nx\n```", "", "t\n\n", "one\n```sh\nls\n```"] {
        check(SegCodec.serialize(SegCodec.parse(src)) == src, "segcodec round trip: \(src.debugDescription)")
    }
    check(SegCodec.parse("a\n```jsx\nx\n```").filter(\.isCode).first?.lang == "jsx", "segcodec keeps language")
}

func markdownBlocks() {
    let blocks = MDParser.parse("# T\n\n- a\n- [x] b\n\n```sh\nls\n```\n\n| h |\n|---|\n| v |")
    check(blocks.count == 4, "markdown block count \(blocks.count)")
    check(MDParser.headings("# T\ntext\n## S").map(\.level) == [1, 2], "markdown headings")
}

func readOnlyGuard() {
    check(DBQueryView.isReadOnly("SELECT 1;"), "select allowed")
    check(DBQueryView.isReadOnly("with x as (select 1) select * from x"), "with allowed")
    check(!DBQueryView.isReadOnly("DELETE FROM t"), "delete rejected")
    check(!DBQueryView.isReadOnly("select 1; drop table t"), "multi statement rejected")
}

func diffMarksChangedLine() {
    let rows = Differ.rows(old: "a\nhello world\nc", new: "a\nhello brave\nc", ignoreWhitespace: false)
    check(rows.map(\.kind) == [.same, .del, .add, .same], "diff kinds")
}

func cron() {
    check(Cron.parse("*/15 9-17 * * mon-fri") != nil, "cron valid")
    check(Cron.parse("61 * * * *") == nil, "cron invalid")
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let from = cal.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 8, minute: 59))!
    let runs = Cron.nextRuns("0 9 * * *", count: 2, from: from, calendar: cal)
    check(runs.count == 2, "cron run count")
    check(runs.count == 2 && cal.component(.hour, from: runs[0]) == 9, "cron first hour")
    check(runs.count == 2 && cal.component(.day, from: runs[1]) == 2, "cron second day")
}

func cronNL() {
    let cases: [(String, String)] = [
        ("every 5 minutes", "*/5 * * * *"),
        ("every minute", "* * * * *"),
        ("every hour", "0 * * * *"),
        ("every 2 hours", "0 */2 * * *"),
        ("every day at 9am", "0 9 * * *"),
        ("daily at midnight", "0 0 * * *"),
        ("every weekday at 8:30am", "30 8 * * 1-5"),
        ("every monday and friday at 2pm", "0 14 * * 1,5"),
        ("every monday to friday at 17:00", "0 17 * * 1-5"),
        ("1st of every month at midnight", "0 0 1 * *"),
        ("every 15 minutes between 9am and 5pm on weekdays", "*/15 9-17 * * 1-5"),
        ("every sunday at 3:30 pm in june", "30 15 * 6 0"),
        ("weekly", "0 0 * * 0"),
        ("every 3 days at noon", "0 12 */3 * *"),
    ]
    for (text, want) in cases {
        let got = CronNL.parse(text)?.expr ?? "nil"
        check(got == want, "cronNL '\(text)' -> \(got), want \(want)")
    }
    check(CronNL.parse("blah blah") == nil, "cronNL rejects gibberish")
}

func ptyPassword() {
    let r = ConnectionManager.ptyRun("printf 'Password: '; read -s x; [ \"$x\" = secret ]", password: { "secret" }, timeout: 10)
    check(r.code == 0, "pty password injected: \(r.out)")
    let w = ConnectionManager.ptyRun("printf 'Password: '; read -s x; [ \"$x\" = secret ]", password: { nil }, timeout: 2)
    check(w.code != 0, "pty without password fails")
}

func liveEditor() {
    _ = NSApplication.shared
    func make(_ s: String) -> MDTextView {
        let tv = MDTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        tv.string = s
        tv.setSelectedRange(NSRange(location: (s as NSString).length, length: 0))
        return tv
    }
    var tv = make("- a"); tv.insertNewline(nil)
    check(tv.string == "- a\n- ", "bullet continues: \(tv.string.debugDescription)")
    tv = make("- a\n- "); tv.insertNewline(nil)
    check(tv.string == "- a\n", "empty bullet exits: \(tv.string.debugDescription)")
    tv = make("1. x"); tv.insertNewline(nil)
    check(tv.string == "1. x\n2. ", "numbered continues: \(tv.string.debugDescription)")
    tv = make("- [x] done"); tv.insertNewline(nil)
    check(tv.string == "- [x] done\n- [ ] ", "todo continues: \(tv.string.debugDescription)")
    tv = make("plain"); tv.insertNewline(nil)
    check(tv.string == "plain\n", "plain newline")
    tv = make("# Title\n**b** `c`"); tv.restyle()
    let f = tv.textStorage!.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
    check((f?.pointSize ?? 0) > 25, "heading is large")
}

func userPath() {
    let path = UserEnv.env["PATH"] ?? ""
    check(path.contains("/opt/homebrew/bin") && path.contains(NSHomeDirectory() + "/bin"), "user PATH merged: \(path)")
    let r = shell("command -v alloydb-auth-proxy >/dev/null || [ ! -x $HOME/bin/alloydb-auth-proxy ]")
    check(r.code == 0, "shell finds ~/bin tools")
}

func hexAndSearch() {
    check(HexTool.convert("48 65 6c 6c 6f", decode: true) == "Hello", "hex decode")
    check(HexTool.convert("0x48,0x69", decode: true) == "Hi", "hex decode 0x")
    check(HexTool.convert("Hi", decode: false) == "48 69", "hex encode")
    check(HexTool.convert("e1ba", decode: true).hasPrefix("(not valid UTF-8"), "hex bad utf8")
    check(HexTool.convert("abc", decode: true).hasPrefix("Invalid"), "hex odd")
    check(OutputSearch.count("{\n  \"Name\": \"a\",\n  \"name2\": 1\n}", "name") == 2, "search count")
    let a = OutputSearch.highlight("a\nfoo\nb", term: "FOO", onlyMatches: true)
    check(String(a.characters).contains("foo") && !String(a.characters).contains("\nb"), "only matching lines")
}

func sqlFormat() {
    let out = SQLFormat.format("select a,b from t where x=1 and y=2 order by a")
    check(out == "SELECT a,\n  b\nFROM t\nWHERE x = 1\n  AND y = 2\nORDER BY a", "sql format: \(out.debugDescription)")
}

func csvAndInsert() {
    check(CSVTool.parseCSV("a,b\n\"x,1\",2").last == ["x,1", "2"], "csv quoted comma")
    let ins = CSVTool.csvToInserts("id,name\n1,O'Neil", table: "u")
    check(ins == "INSERT INTO u (id, name) VALUES (1, 'O''Neil');", "csv insert: \(ins)")
    check(CSVTool.jsonToCSV("[{\"a\":1,\"b\":\"x,y\"}]").contains("\"x,y\""), "json to csv quoting")
}

func jsonToTypeScript() {
    let ts = TSGen.generate("{\"id\":1,\"tags\":[\"a\"],\"owner\":{\"name\":\"x\"},\"opt\":null}")
    check(ts.contains("interface Root"), "ts root interface: \(ts)")
    check(ts.contains("tags: string[];"), "ts array")
    check(ts.contains("owner: Owner;"), "ts nested")
}

func objectId() {
    let id = IDGen.objectId()
    check(id.count == 24, "objectid length")
    check(IDGen.objectIdDate(id) != nil, "objectid decode")
}

func timestamp() {
    check(ToolsView.time("01-11-2026 00:00:00").contains("Unix (s):   1793466000"), "friendly date gmt+7")
    let out = ToolsView.time("1793350853000")
    check(out.contains("Unix (ms):  1793350853000"), "timestamp ms")
    check(out.contains("+07:00"), "timestamp gmt+7")
}

segCodecRoundTrip(); markdownBlocks(); readOnlyGuard(); diffMarksChangedLine(); cron()
func noteLinks() {
    check(NotesStore.wikiLinks("see [[A b]] and [[C|alias]], again [[A b]] and [[ ]]") == ["A b", "C"], "wiki links parsed, deduped")
    check(NotesStore.wordCount("one two\n three") == 3, "word count")
    do {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("devhub-notes-\(UUID().uuidString)")
        for d in ["a", "node_modules/pkg", "b/build"] { try? fm.createDirectory(at: root.appendingPathComponent(d), withIntermediateDirectories: true) }
        for f in ["a/one.md", "two.md", "node_modules/pkg/README.md", "b/build/gen.md", "a/skip.txt"] {
            try? "# x".write(to: root.appendingPathComponent(f), atomically: true, encoding: .utf8)
        }
        let r = NotesStore.walk(root.path, indexed: [:])
        check(Set(r.found.keys.map { URL(fileURLWithPath: $0).lastPathComponent }) == ["one.md", "two.md"] && r.complete && r.warning == nil,
              "notes walk: skips node_modules/build and non-md files")
        check(r.changed.count == 2, "notes walk: new files are read for indexing")
        let again = NotesStore.walk(root.path, indexed: r.found)
        check(again.changed.isEmpty, "notes walk: unchanged files are not re-read")
        let top = NotesStore.walk(root.path, indexed: [:], recursive: false)
        check(top.found.keys.map { URL(fileURLWithPath: $0).lastPathComponent } == ["two.md"], "notes walk: subfolders off = only top-level files")
        let capped = NotesStore.walk(root.path, indexed: [:], maxNotes: 1)
        check(!capped.complete && capped.found.count == 1 && capped.warning != nil, "notes walk: big folder stops early and warns")
        try? fm.removeItem(at: root)
    }
}

func dueDates() {
    let cal = Calendar.current
    let today = cal.startOfDay(for: Date())
    check(dueLabel(today).hasPrefix("Today"), "due: today label")
    check(dueLabel(cal.date(byAdding: .day, value: 1, to: today)!).hasPrefix("Tomorrow"), "due: tomorrow label")
    check(dueLabel(cal.date(byAdding: .day, value: -3, to: today)!).hasPrefix("3 days overdue"), "due: overdue label")
    check(!isOverdue(today), "due: date-only today is not overdue")
    let past = cal.date(byAdding: .minute, value: -5, to: Date())!
    check(!dueHasTime(today) && (!dueHasTime(past) || isOverdue(past)), "due: past timed date is overdue")
    let p = subProgress([SubDraft(title: "a", done: true), SubDraft(title: "b", done: false), SubDraft(title: "c", done: false)])
    check(p.percent == 33 && p.done == 1, "subtask progress 33%")
    check(dueBucket(nil) == .none && dueBucket(today) == .today, "bucket: none/today")
    check(dueBucket(cal.date(byAdding: .day, value: -2, to: today)!) == .overdue, "bucket: overdue")
    check(dueBucket(cal.date(byAdding: .day, value: 3, to: today)!) == .upcoming, "bucket: upcoming")
    let week = calendarDays(anchor: Date(), week: true)
    var mon = Calendar.current; mon.firstWeekday = 2
    check(week.count == 7 && mon.component(.weekday, from: week[0]) == 2, "calendar: Monday-first week")
    let month = calendarDays(anchor: Date(), week: false)
    check(month.count % 7 == 0 && month.count >= 28, "calendar: month grid is whole weeks")
}
func sidebarBadge() {
    let cal = Calendar.current
    func item(_ due: Date?, done: Date? = nil, deleted: Bool = false) -> TodoItem {
        TodoItem(id: 1, title: "t", detail: "", priority: 0, due: due, created: Date(), done: done, deleted: deleted)
    }
    let past = cal.date(byAdding: .day, value: -2, to: Date())!, later = cal.date(byAdding: .day, value: 5, to: Date())!
    let n = todoAttentionCount([item(past), item(Date()), item(later), item(nil), item(past, done: Date()), item(past, deleted: true)])
    check(n == 2, "sidebar badge: counts open overdue + today only")
}
func todoBridge() {
    let path = NSTemporaryDirectory() + "bridge-\(UUID().uuidString).sqlite"
    defer { try? FileManager.default.removeItem(atPath: path) }
    guard let db = try? TodoBridge.open(path) else { check(false, "bridge: open"); return }
    defer { sqlite3_close(db) }
    func run(_ a: [String]) -> String {
        do { return try TodoBridge.execute(try TodoBridge.parse(a), db: db) } catch let f as TodoBridge.Failure { return "ERR " + f.message } catch { return "ERR" }
    }
    check(run(["create", "--title", "Release", "--subs", "Step 1 Spec, Step 2 Build"]).hasPrefix("created"), "bridge: create")
    check(run(["create", "--title", "release", "--subs", "Step 1 Spec,Step 3 Ship"]).contains("+1"), "bridge: create is idempotent and adds only new subs")
    check(run(["sub", "--todo", "Release", "--step", "Step 1", "--status", "done", "--note", "wrote spec.md"]).hasSuffix("done"), "bridge: prefix match + done")
    var subs = TodoBridge.subs(db, TodoBridge.findTodo(db, "Release")!.id)
    check(subs.count == 3 && subs[0].done && !subs[1].done, "bridge: done ticks only that sub-item")
    _ = run(["sub", "--todo", "Release", "--step", "Step 1 Spec", "--status", "rework", "--note", "AC changed"])
    subs = TodoBridge.subs(db, TodoBridge.findTodo(db, "Release")!.id)
    let notes = TodoBridge.loadNotes(db)[subs[0].id] ?? []
    check(!subs[0].done && notes.count == 2 && notes[0].note == "wrote spec.md" && notes[1].status == "rework", "bridge: rework un-ticks and history is appended in order")
    check(run(["sub", "--todo", "Release", "--step", "Step", "--status", "done"]).hasPrefix("ERR"), "bridge: ambiguous prefix is rejected")
    check(run(["sub", "--todo", "Nope", "--step", "Step 1", "--status", "done"]).hasPrefix("ERR"), "bridge: unknown todo is rejected")
    check((try? TodoBridge.parse(["sub", "--todo", "x", "--step", "y", "--status", "bogus"])) == nil, "bridge: invalid status rejected at parse")
    check(run(["status", "--todo", "Release"]).contains("[ ] Step 1 Spec (rework)"), "bridge: status report shows latest status")
}
func todoPalette() {
    func t(_ id: Int64, _ title: String, detail: String = "", done: Bool = false, deleted: Bool = false) -> TodoItem {
        TodoItem(id: id, title: title, detail: detail, priority: 0, due: nil, created: Date(), done: done ? Date() : nil, deleted: deleted)
    }
    let items = [t(1, "Home work", done: true), t(2, "Homework planning"), t(3, "Gone home", deleted: true), t(4, "Release", detail: "ship the kafka fix")]
    let subs: [Int64: [SubDraft]] = [1: [SubDraft(dbId: 10, title: "Math", done: true)], 4: [SubDraft(dbId: 11, title: "Deploy", done: false)]]
    let notes: [Int64: [SubNote]] = [11: [SubNote(id: 1, subId: 11, todoId: 4, at: Date(), author: "ai", status: "done", note: "deployed to test env")]]
    let h = todoSearch(items, subs: subs, notes: notes, query: "home")
    check(h.map(\.item.id) == [2, 1], "palette todos: open first, then done; deleted skipped")
    check(todoSearch(items, subs: subs, notes: notes, query: "math").first?.sub?.title == "Math", "palette todos: matches sub-task title")
    let viaNote = todoSearch(items, subs: subs, notes: notes, query: "deployed test")
    check(viaNote.count == 1 && viaNote[0].sub?.title == "Deploy" && viaNote[0].via == "deployed to test env", "palette todos: matches sub-task by report note")
    check(todoSearch(items, subs: subs, notes: notes, query: "kafka").first?.via == "ship the kafka fix", "palette todos: matches description")
    check(todoSearch(items, subs: subs, notes: notes, query: "  ").isEmpty, "palette todos: empty query returns nothing")
}
func skillStats() {
    func ev(_ type: String, _ data: String, ts: String = "2026-11-20T10:00:00.000Z") -> String {
        "{\"type\":\"\(type)\",\"data\":{\(data)},\"id\":\"x\",\"timestamp\":\"\(ts)\"}"
    }
    let lines = [
        ev("user.message", "\"content\":\"/jira-reader DEV-1\""),
        ev("skill.invoked", "\"name\":\"jira-reader\",\"trigger\":\"user-invoked\""),
        ev("assistant.turn_start", "\"turnId\":\"1\""),
        ev("tool.execution_complete", "\"success\":true,\"result\":\"{\\\"success\\\":false}\""),
        ev("session.usage_record", "\"usage\":{\"inputTokens\":100,\"outputTokens\":20}"),
        ev("tool.execution_complete", "\"success\":false,\"result\":\"x\""),
        ev("user.message", "\"content\":\"sai rồi, làm lại\""),
        ev("skill.invoked", "\"name\":\"writing-plans\",\"trigger\":\"agent-invoked\""),
        ev("assistant.turn_start", "\"turnId\":\"2\""),
        ev("tool.execution_complete", "\"success\":true,\"result\":\"ok\""),
    ].joined(separator: "\n")
    let runs = SkillAnalyzer.runs(source: "copilot", session: "s1", events: SkillAnalyzer.parse(lines))
    check(runs.map(\.name) == ["jira-reader", "writing-plans"], "skills: both calls found")
    let a = runs[0], b = runs[1]
    check(a.userInvoked && !b.userInvoked, "skills: user vs agent trigger")
    check(a.tools == 2 && a.failed == 1 && a.tokens == 120 && a.turns == 1, "skills: window counts (success flag read before result text)")
    check(a.reworked && !a.completed, "skills: correction message = rework; last tool failed = not completed")
    check(a.autoScore == 30 && b.autoScore == 100, "skills: score 100-20-25-25=30 vs clean run 100")
    check(a.prompt == "/jira-reader DEV-1", "skills: prompt = last user message before the call")
    check(!SkillAnalyzer.isCorrection(String(repeating: "again ", count: 40)), "skills: long messages are not corrections")
    var ratings: [String: Int] = [a.id: 1]
    check(effectiveScore(a, ratings: ratings) == 100, "skills: thumbs up overrides auto score")
    ratings[b.id] = -1
    let rows = skillRows(runs, ratings: ratings, now: SkillAnalyzer.iso("2026-11-21T10:00:00.000Z")!)
    check(rows.count == 2 && rows.first { $0.name == "writing-plans" }?.down == 1, "skills: rows aggregate ratings")
    check(rows.first { $0.name == "jira-reader" }?.spark.last == 0 && rows.first { $0.name == "jira-reader" }?.spark[28] == 1, "skills: sparkline bucket by day")
}
func skillWiki() {
    var a = WikiEntry(); a.name = "create-pr"; a.tagline = "Tạo pull request từ nhánh hiện tại"; a.category = "Git & Delivery"
    a.keywords = ["tạo PR", "pull request"]
    a.useCases = [WikiUseCase(title: "Đẩy code lên review", scenario: "Sau khi commit xong, mở PR với mô tả tiếng Anh")]
    var b = WikiEntry(); b.name = "kafka-debug"; b.tagline = "Điều tra consumer lag"; b.keywords = ["đứt kết nối", "kafka"]
    b.whenToUse = ["Khi consumer group bị lag"]
    let all = [a, b]
    check(wikiSearch(all, query: "tao pr").first?.entry.name == "create-pr", "wiki: diacritic-insensitive keyword match")
    check(wikiSearch(all, query: "dut ket noi").map(\.entry.name) == ["kafka-debug"], "wiki: đ folds to d")
    check(wikiSearch(all, query: "review").first?.snippet.contains("review") == true, "wiki: snippet shows the matching use case")
    check(wikiSearch(all, query: "pull kafka").isEmpty, "wiki: all words must match one entry")
    check(wikiSearch(all, query: "").count == 2, "wiki: empty query lists everything")
    let dec = try? JSONDecoder().decode(WikiEntry.self, from: Data("{\"name\":\"x\",\"examples\":[{\"prompt\":\"p\"}]}".utf8))
    check(dec?.name == "x" && dec?.examples.first?.prompt == "p" && dec?.category == "Other", "wiki: lenient decoding of partial entries")
    let inst = ["create-pr": InstalledSkill(name: "create-pr", path: "/x", sha: "new", description: "")]
    var stale = a; stale.sourceSha = "old"
    check(wikiStatus("create-pr", entries: ["create-pr": stale], installed: inst) == .outdated, "wiki: changed SKILL.md = outdated")
    stale.sourceSha = "new"
    check(wikiStatus("create-pr", entries: ["create-pr": stale], installed: inst) == .current, "wiki: same hash = current")
    check(wikiStatus("create-pr", entries: [:], installed: inst) == .missing, "wiki: installed without entry = missing")
    check(SkillCatalog.frontmatter("---\nname: n\ndescription: >\n  line one\n  line two\n---\nbody", "description") == "line one line two", "wiki: folded frontmatter description")
}
func usReviewShortcuts() {
    let enc = { (m: [String: Combo]) in try? JSONEncoder().encode(m) }
    var saved = ShortcutStore.defaults(); saved["usreview.post"] = nil
    check(ShortcutStore.load(enc(saved))["usreview.post"]?.key == "p", "shortcuts: load merges missing default ids")
    saved["usreview.edit"] = .cmd("k")
    check(ShortcutStore.load(enc(saved))["usreview.edit"] == .cmd("k"), "shortcuts: load keeps saved user bindings")
    let allIds = Set(ShortcutStore.defaults().keys)
    var cleared = ShortcutStore.defaults(); cleared["tab.notes"] = nil
    check(ShortcutStore.load(enc(cleared), known: allIds)["tab.notes"] == nil, "shortcuts: cleared binding stays cleared on load")
    var taken = ShortcutStore.defaults(); taken["usreview.post"] = nil; taken["tab.notes"] = Combo(key: "p", mods: 0)
    check(ShortcutStore.load(enc(taken), known: allIds.subtracting(["usreview.post"]))["usreview.post"] == nil, "shortcuts: new default skipped when its combo is taken")
    check(ShortcutStore.defaults()["tab.\(Tab.usReview.rawValue)"] == nil && Tab.defaultOrder.count == 10, "shortcuts: 10th tab has no default combo")
    check(ShortcutRecorder.allowsBare("usreview.post") && !ShortcutRecorder.allowsBare("tab.notes"), "shortcuts: bare keys only for usreview ids")
}
func usReviewStore() {
    let us = { (k: String, st: String, stopped: Double?, dis: Double?) in USRow(key: k, title: "", state: st, jiraStatus: "", addedAt: 1, stoppedAt: stopped, reopenedAt: nil, dismissedAt: dis) }
    let g = USReviewLogic.groupUS([us("A", "running", nil, nil), us("B", "stopped", 10, nil), us("C", "auto-stopped", 20, nil), us("D", "stopped", 30, 31)])
    check(g.active.map(\.key) == ["A"] && g.stopped.map(\.key) == ["D", "C", "B"], "usreview: groupUS splits, keeps dismissed in stopped, newest stop first")
    let pr = { (sha: String, reviewed: String?, chat: String?, missed: Double?) in PRRow(id: 1, repo: "r", number: 1, title: "", url: "", headRef: "", headSha: sha, isDraft: false, state: "OPEN", lastPushAt: 0, reviewedSha: reviewed, chatSession: chat, link: "key", missedAt: missed) }
    let run = { (st: String) in RunRow(id: 1, usKey: "A", prId: 1, trigger: "pr", mode: "first", headSha: "s", status: st, attempts: 0, queuedAt: 0, startedAt: nil, finishedAt: nil, error: nil) }
    let draft = { (st: String) in DraftRow(id: 1, runId: 1, usKey: "A", prId: 1, kind: "comment", severity: "major", path: nil, line: nil, lineText: nil, body: "b", skill: "s", headSha: "s", status: st, edited: false, updatedAfterChat: false, githubUrl: nil, createdAt: 0) }
    check(USReviewLogic.prBadge(pr("s", nil, nil, nil), runs: [run("running")], drafts: []) == .running, "usreview: badge running")
    check(USReviewLogic.prBadge(pr("s", nil, "warp", nil), runs: [run("ok")], drafts: [draft("open")]) == .chatting, "usreview: badge chatting beats drafts")
    check(USReviewLogic.prBadge(pr("s", "s", nil, 5), runs: [], drafts: []) == .missed, "usreview: badge missed")
    check(USReviewLogic.prBadge(pr("s", "s", nil, nil), runs: [run("ok")], drafts: [draft("open"), draft("open"), draft("stale"), draft("posted")]) == .needsAction(2), "usreview: badge needsAction counts open only")
    check(USReviewLogic.prBadge(pr("s", "s", nil, nil), runs: [run("ok")], drafts: [draft("posted")]) == .reviewed, "usreview: badge reviewed")
    check(USReviewLogic.prBadge(pr("new", "s", nil, nil), runs: [run("ok")], drafts: []) == .waitingSettle, "usreview: badge waitingSettle when sha not reviewed")
    var manual = pr("s", nil, nil, nil); manual.manualReviewSha = "s"
    check(USReviewLogic.prBadge(manual, runs: [], drafts: []) == .manualReview, "usreview: badge manualReview when no skill routes the head")
    var manualOld = pr("new", nil, nil, nil); manualOld.manualReviewSha = "s"
    check(USReviewLogic.prBadge(manualOld, runs: [], drafts: []) == .waitingSettle, "usreview: manual flag for an older head is ignored")
    check(USReviewLogic.prBadge(manual, runs: [run("running")], drafts: []) == .running, "usreview: running beats manualReview")
    check(USReviewLogic.draftActions(draft("stale")) == [.drop, .chat], "usreview: stale draft offers only chat/drop; re-checking is one PR-level refresh")
    check(USReviewLogic.draftActions(draft("open")).isSuperset(of: [.post, .pending]) && USReviewLogic.draftActions(draft("posted")).isEmpty, "usreview: open draft actions, decided draft none")

    var fsnap = USSnapshot()
    fsnap.us = [us("A", "running", nil, nil), us("B", "stopped", 10, nil)]
    fsnap.draftsByPR = [1: [draft("open"), draft("open")], 2: [DraftRow(id: 9, runId: 1, usKey: "B", prId: 2, kind: "comment", severity: "major", path: nil, line: nil, lineText: nil, body: "b", skill: "s", headSha: "s", status: "open", edited: false, updatedAfterChat: false, githubUrl: nil, createdAt: 0)]]
    check(USReviewLogic.openDraftCount(fsnap) == 2, "usreview badge: drafts of stopped US are not counted")
    let fp = USReviewLogic.healthFingerprint(fsnap)
    check(fp == USReviewLogic.healthFingerprint(fsnap), "usreview health: fingerprint stable for identical snapshot")
    var changed = fsnap; changed.runsByPR[1] = [run("failed")]
    check(fp != USReviewLogic.healthFingerprint(changed), "usreview health: fingerprint changes when a run appears")
    check(USReviewLogic.healthStep(current: fp, lastRequested: fp, busy: false) == .skip, "usreview health: unchanged data after health's own wal churn does not refresh (loop break)")
    check(USReviewLogic.healthStep(current: fp, lastRequested: nil, busy: false) == .refresh && USReviewLogic.healthStep(current: fp, lastRequested: "x", busy: false) == .refresh, "usreview health: first load and changed data refresh")
    check(USReviewLogic.healthStep(current: fp, lastRequested: "x", busy: true) == .deferred && USReviewLogic.healthStep(current: fp, lastRequested: fp, busy: true) == .skip, "usreview health: change while in flight is deferred, not dropped")

    let path = NSTemporaryDirectory() + "usr-\(UUID().uuidString).sqlite"
    defer { try? FileManager.default.removeItem(atPath: path) }
    check(USReviewStore.load(path: path) == nil, "usreview: missing db loads nil")
    var db: OpaquePointer?
    sqlite3_open(path, &db)
    let ddl = """
    CREATE TABLE kv (key TEXT PRIMARY KEY, value TEXT NOT NULL);
    CREATE TABLE us (key TEXT PRIMARY KEY, title TEXT NOT NULL DEFAULT '', state TEXT NOT NULL, jira_status TEXT NOT NULL DEFAULT '', added_at REAL NOT NULL, stopped_at REAL, reopened_at REAL, dismissed_at REAL);
    CREATE TABLE prs (id INTEGER PRIMARY KEY AUTOINCREMENT, repo TEXT NOT NULL, number INTEGER NOT NULL, title TEXT NOT NULL, url TEXT NOT NULL, head_ref TEXT NOT NULL, head_sha TEXT NOT NULL, is_draft INTEGER NOT NULL DEFAULT 0, state TEXT NOT NULL, gh_updated_at REAL NOT NULL, last_push_at REAL NOT NULL, reviewed_sha TEXT, chat_session TEXT);
    CREATE TABLE pr_us (pr_id INTEGER NOT NULL, us_key TEXT NOT NULL, link TEXT NOT NULL, missed_at REAL);
    CREATE TABLE runs (id INTEGER PRIMARY KEY AUTOINCREMENT, us_key TEXT NOT NULL, pr_id INTEGER NOT NULL, event_id TEXT NOT NULL, trigger TEXT NOT NULL, mode TEXT NOT NULL, head_sha TEXT NOT NULL, since_sha TEXT, skills TEXT NOT NULL, session TEXT NOT NULL, status TEXT NOT NULL, attempts INTEGER NOT NULL DEFAULT 0, pid INTEGER, queued_at REAL NOT NULL, started_at REAL, finished_at REAL, error TEXT);
    CREATE TABLE drafts (id INTEGER PRIMARY KEY AUTOINCREMENT, run_id INTEGER NOT NULL, us_key TEXT NOT NULL, pr_id INTEGER NOT NULL, kind TEXT NOT NULL, severity TEXT NOT NULL, path TEXT, line INTEGER, line_text TEXT, in_reply_to INTEGER, body TEXT NOT NULL, skill TEXT NOT NULL, head_sha TEXT NOT NULL, status TEXT NOT NULL, edited INTEGER NOT NULL DEFAULT 0, updated_after_chat INTEGER NOT NULL DEFAULT 0, github_url TEXT, created_at REAL NOT NULL, decided_at REAL);
    CREATE TABLE proposals (id INTEGER PRIMARY KEY AUTOINCREMENT, us_key TEXT NOT NULL, run_id INTEGER, section TEXT NOT NULL, text TEXT NOT NULL, status TEXT NOT NULL, created_at REAL NOT NULL, decided_at REAL);
    CREATE TABLE tick_log (id INTEGER PRIMARY KEY AUTOINCREMENT, at REAL NOT NULL, outcome TEXT NOT NULL, prs_seen INTEGER NOT NULL DEFAULT 0, enqueued INTEGER NOT NULL DEFAULT 0, error TEXT);
    INSERT INTO kv VALUES ('polling','on');
    INSERT INTO us (key,title,state,added_at) VALUES ('OMP-1','t','running',1);
    INSERT INTO prs (repo,number,title,url,head_ref,head_sha,state,gh_updated_at,last_push_at,chat_session) VALUES ('o/r',7,'pr','u','b','abc','OPEN',1,2,'warp');
    INSERT INTO pr_us VALUES (1,'OMP-1','key',9);
    INSERT INTO runs (us_key,pr_id,event_id,trigger,mode,head_sha,skills,session,status,queued_at) VALUES ('OMP-1',1,'e1','pr','first','abc','[]','s','ok',1),('OMP-1',1,'e2','push','followup','abc','[]','s','running',2);
    INSERT INTO drafts (run_id,us_key,pr_id,kind,severity,path,line,body,skill,head_sha,status,created_at) VALUES (1,'OMP-1',1,'comment','major','a.ts',4,'body','s','abc','stale',3);
    INSERT INTO proposals (us_key,section,text,status,created_at) VALUES ('OMP-1','Rules','x','open',1),('OMP-1','Rules','y','approved',1);
    INSERT INTO tick_log (at,outcome,prs_seen,enqueued) VALUES (1,'ok',3,1),(2,'error',0,0);
    """
    sqlite3_exec(db, ddl, nil, nil, nil); sqlite3_close(db)
    let snap = USReviewStore.load(path: path)
    let p = snap?.prsByUS["OMP-1"]?.first
    check(snap?.us.first?.key == "OMP-1" && p?.number == 7 && p?.chatSession == "warp" && p?.missedAt == 9, "usreview: load joins prs via pr_us")
    check(snap?.runsByPR[1]?.first?.status == "running" && snap?.draftsByPR[1]?.first?.line == 4 && snap?.draftsByPR[1]?.first?.status == "stale", "usreview: load runs newest first and drafts by PR")
    check(snap?.proposalsByUS["OMP-1"]?.count == 1 && snap?.pollingOn == true && snap?.lastTick?.outcome == "error", "usreview: load open proposals, polling, last tick")
    check(snap != nil && snap?.draftsByPR[1]?.first?.bodyVi == nil, "usreview: v1 db without drafts.body_vi loads, bodyVi nil")
    let v2path = NSTemporaryDirectory() + "usr-v2-\(UUID().uuidString).sqlite"
    defer { try? FileManager.default.removeItem(atPath: v2path) }
    var v2: OpaquePointer?
    sqlite3_open(v2path, &v2)
    sqlite3_exec(v2, ddl + "ALTER TABLE drafts ADD COLUMN body_vi TEXT; PRAGMA user_version=2; UPDATE drafts SET body_vi='bản VI';", nil, nil, nil); sqlite3_close(v2)
    let v2snap = USReviewStore.load(path: v2path)
    check(v2snap?.draftsByPR[1]?.first?.bodyVi == "bản VI" && v2snap?.draftsByPR[1]?.first?.body == "body", "usreview: v2 db reads drafts.body_vi next to the EN body")
    check(v2snap?.prsByUS["OMP-1"]?.first?.manualReviewSha == nil, "usreview: v2 db without prs.manual_review_sha loads, flag nil")
    let v3path = NSTemporaryDirectory() + "usr-v3-\(UUID().uuidString).sqlite"
    defer { try? FileManager.default.removeItem(atPath: v3path) }
    var v3: OpaquePointer?
    sqlite3_open(v3path, &v3)
    sqlite3_exec(v3, ddl + "ALTER TABLE drafts ADD COLUMN body_vi TEXT; ALTER TABLE prs ADD COLUMN manual_review_sha TEXT; UPDATE prs SET manual_review_sha='abc';", nil, nil, nil); sqlite3_close(v3)
    check(USReviewStore.load(path: v3path)?.prsByUS["OMP-1"]?.first?.manualReviewSha == "abc", "usreview: v3 db reads prs.manual_review_sha")
    let viDraft = { (vi: String?) in DraftRow(id: 1, runId: 1, usKey: "A", prId: 1, kind: "comment", severity: "nit", path: nil, line: nil, lineText: nil, body: "en", skill: "", headSha: "s", status: "open", edited: false, updatedAfterChat: false, githubUrl: nil, createdAt: 0, bodyVi: vi) }
    check(USReviewNav.viBody(viDraft("vi")) == "vi" && USReviewNav.viBody(viDraft(nil)) == nil && USReviewNav.viBody(viDraft(" \n")) == nil, "usreview view: blank or missing VI copy falls back to EN")
    let wpath = NSTemporaryDirectory() + "usr-wal-\(UUID().uuidString).sqlite"
    defer { for x in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: wpath + x) } }
    try? FileManager.default.copyItem(atPath: path, toPath: wpath)
    var wal: OpaquePointer?
    sqlite3_open(wpath, &wal); sqlite3_exec(wal, "PRAGMA journal_mode=WAL;", nil, nil, nil); sqlite3_close(wal)
    let idle = !FileManager.default.fileExists(atPath: wpath + "-shm") ? USReviewStore.load(path: wpath) : nil
    check(idle?.us.first?.key == "OMP-1", "usreview: WAL db with no -shm (engine idle) still loads read-only")
    let lpath = NSTemporaryDirectory() + "usr-live-\(UUID().uuidString).sqlite"
    defer { for x in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: lpath + x) } }
    var writer: OpaquePointer?
    sqlite3_open(lpath, &writer)
    sqlite3_exec(writer, "PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0;", nil, nil, nil)
    sqlite3_exec(writer, ddl, nil, nil, nil)
    let walSize = (try? FileManager.default.attributesOfItem(atPath: lpath + "-wal")[.size] as? Int) ?? 0
    let live = walSize > 0 ? USReviewStore.load(path: lpath) : nil
    check(live?.us.first?.key == "OMP-1" && live?.draftsByPR[1]?.count == 1, "usreview: rows only in the -wal (engine writing) are read")
    sqlite3_close(writer)
    var broken: OpaquePointer?
    let bpath = NSTemporaryDirectory() + "usr-broken-\(UUID().uuidString).sqlite"
    defer { try? FileManager.default.removeItem(atPath: bpath) }
    sqlite3_open(bpath, &broken)
    sqlite3_exec(broken, "CREATE TABLE us (key TEXT PRIMARY KEY, title TEXT NOT NULL DEFAULT '', state TEXT NOT NULL, jira_status TEXT NOT NULL DEFAULT '', added_at REAL NOT NULL, stopped_at REAL, reopened_at REAL, dismissed_at REAL);", nil, nil, nil); sqlite3_close(broken)
    if case .failed = USReviewStore.read(path: bpath) { check(true, "usreview: missing table is a failure, not a partial snapshot") } else { check(false, "usreview: missing table is a failure, not a partial snapshot") }
    MainActor.assumeIsolated {
        let store = USReviewStore(path: path, refreshesHealth: false)
        check(store.engineInstalled && store.lastError == nil && store.snapshot.us.count == 1, "usreview: store loads snapshot")
        let flaky = USReviewStore(path: bpath, refreshesHealth: false)
        check(flaky.engineInstalled && flaky.lastError != nil, "usreview: unreadable db counts as installed and surfaces error")
        flaky.snapshot = store.snapshot
        flaky.reload()
        check(flaky.engineInstalled && flaky.snapshot.us.count == 1 && flaky.lastError != nil, "usreview: read error keeps previous snapshot")
        var posted: [(String, String, [String: String])] = []
        let watched = USReviewStore(path: path, refreshesHealth: false, notify: { posted.append(($0, $1, $2)) })
        check(posted.isEmpty, "usreview notify: first load never notifies, even with finished runs")
        var w: OpaquePointer?
        sqlite3_open(path, &w)
        sqlite3_exec(w, "UPDATE runs SET status='ok' WHERE id=2; INSERT INTO drafts (run_id,us_key,pr_id,kind,severity,body,skill,head_sha,status,created_at) VALUES (2,'OMP-1',1,'comment','minor','b','s','abc','open',4),(2,'OMP-1',1,'comment','minor','c','s','abc','open',4);", nil, nil, nil)
        watched.reload()
        check(posted.count == 1 && posted[0].0 == "OMP-1 · r#7" && posted[0].1 == "2 draft" && posted[0].2["pr"] == "r#7" && posted[0].2["us"] == "OMP-1", "usreview notify: run turning ok posts '<US> · <repo>#<n>' with its draft count and pr target")
        watched.reload()
        check(posted.count == 1, "usreview notify: an unchanged reload does not repeat")
        sqlite3_exec(w, "UPDATE runs SET status='failed' WHERE id=2;", nil, nil, nil); sqlite3_close(w)
        watched.reload()
        check(posted.count == 2 && posted[1].0 == "Review thất bại" && posted[1].1 == "OMP-1 · r#7", "usreview notify: run turning failed posts 'Review thất bại'")
        check(USReviewLogic.openDraftCount(watched.snapshot) == 2, "usreview badge: counts open drafts of active US, not stale ones")
    }
}
func usReviewHealth() {
    let run = { (id: Int64, st: String) in RunRow(id: id, usKey: "A", prId: 1, trigger: "pr", mode: "first", headSha: "s", status: st, attempts: 0, queuedAt: 0, startedAt: nil, finishedAt: nil, error: nil) }
    check(USReviewLogic.newlyFinished([run(1, "running")], [run(1, "ok")]).map(\.id) == [1], "usreview newlyFinished: running -> ok")
    check(USReviewLogic.newlyFinished([run(1, "queued")], [run(1, "failed")]).map(\.id) == [1], "usreview newlyFinished: queued -> failed")
    check(USReviewLogic.newlyFinished([run(1, "ok")], [run(1, "ok")]).isEmpty, "usreview newlyFinished: already ok is not new")
    check(USReviewLogic.newlyFinished([run(1, "running")], [run(1, "stopped")]).isEmpty, "usreview newlyFinished: stopped is not announced")
    check(USReviewLogic.newlyFinished([run(1, "ok")], [run(2, "ok"), run(1, "ok")]).map(\.id) == [2], "usreview newlyFinished: run first seen already finished")
    let json = #"{"failedRuns":[{"runId":4,"pr":"fe#9","error":"boom","at":10}],"stuckRuns":[{"runId":5,"pr":"be#2","startedAt":3}],"perSkill":[{"skill":"sec","posted":2,"edited":1,"dropped":1,"editDropRate":0.5}],"lastTick":{"at":7,"outcome":"ok","error":null}}"#
    let h = USHealth.parse(json)
    check(h?.warnings == 2 && h?.failedRuns.first?.pr == "fe#9" && h?.stuckRuns.first?.runId == 5 && h?.perSkill.first?.editDropRate == 0.5 && h?.lastTick?.outcome == "ok" && h?.lastTick?.error == nil, "usreview health: parses engine JSON")
    check(USHealth.parse("not json") == nil && USHealth.parse(#"{"failedRuns":[],"stuckRuns":[],"perSkill":[],"lastTick":null}"#)?.warnings == 0, "usreview health: garbage is nil, empty is healthy")
}
func usReviewView() {
    check(Combo(key: "↓", mods: 0).keyEquivalent.character == KeyEquivalent.downArrow.character, "usreview view: ↓ combo maps to downArrow")
    check(Combo(key: "↑", mods: 0).keyEquivalent.character == KeyEquivalent.upArrow.character && Combo(key: "p", mods: 0).keyEquivalent.character == "p", "usreview view: ↑ maps to upArrow, letters unchanged")
    check(USReviewNav.eventKey(keyCode: 125, chars: "\u{F701}") == "↓" && USReviewNav.eventKey(keyCode: 126, chars: nil) == "↑" && USReviewNav.eventKey(keyCode: 35, chars: "P") == "p", "usreview view: event key normalises arrows and case")
    let map = ShortcutStore.defaults()
    check(USReviewNav.actionId(key: "p", mods: [], map: map) == "usreview.post" && USReviewNav.actionId(key: "↓", mods: [.numericPad, .function], map: map) == "usreview.next", "usreview view: bare key resolves its usreview action")
    check(USReviewNav.actionId(key: "p", mods: .command, map: map) == nil && USReviewNav.actionId(key: "1", mods: .command, map: map) == nil, "usreview view: modified or non-usreview combos are not routed")
    var custom = map; custom["usreview.post"] = Combo(key: "o", mods: 0)
    check(USReviewNav.actionId(key: "o", mods: [], map: custom) == "usreview.post" && USReviewNav.actionId(key: "p", mods: [], map: custom) == nil, "usreview view: rebinding is honoured")
    check(USReviewNav.shouldRoute(tabSelected: true, textEditing: false, modalOpen: false), "usreview view: routes on the tab with no text focus")
    check(!USReviewNav.shouldRoute(tabSelected: false, textEditing: false, modalOpen: false) && !USReviewNav.shouldRoute(tabSelected: true, textEditing: true, modalOpen: false) && !USReviewNav.shouldRoute(tabSelected: true, textEditing: false, modalOpen: true), "usreview view: no routing off-tab, while typing or with a sheet")
    check(USReviewNav.step([1, 2, 3], from: nil, by: 1) == 1 && USReviewNav.step([1, 2, 3], from: nil, by: -1) == 3, "usreview view: first key picks an end")
    check(USReviewNav.step([1, 2, 3], from: 2, by: 1) == 3 && USReviewNav.step([1, 2, 3], from: 3, by: 1) == 3 && USReviewNav.step([1, 2, 3], from: 1, by: -1) == 1, "usreview view: step moves and clamps")
    check(USReviewNav.step([1, 2], from: 9, by: 1) == 1 && USReviewNav.step([], from: 1, by: 1) == nil, "usreview view: vanished selection restarts, empty list clears")
    check(!USReviewNav.canDrop("") && !USReviewNav.canDrop("  \n\t") && USReviewNav.canDrop(" dup "), "usreview view: drop needs a non-blank reason")
    let sd = { (st: String) in DraftRow(id: 1, runId: 1, usKey: "A", prId: 1, kind: "comment", severity: "nit", path: nil, line: nil, lineText: nil, body: "b", skill: "", headSha: "s", status: st, edited: false, updatedAfterChat: false, githubUrl: nil, createdAt: 0) }
    check(USReviewNav.canSubmit(.edit, sd("open"), text: "x") && USReviewNav.canSubmit(.drop, sd("open"), text: "dup"),
          "usreview view: open Edit/Drop submit on an open draft")
    check(!USReviewNav.canSubmit(.edit, sd("stale"), text: "x") && USReviewNav.canSubmit(.drop, sd("stale"), text: "dup"),
          "usreview view: a draft that went stale can't save its open Edit but can still be dropped")
    check(!USReviewNav.canSubmit(.edit, sd("open"), text: " \n"), "usreview view: blank edit can't be saved")
    let pr = { (id: Int64, sha: String, reviewed: String?, link: String, chat: String?, missed: Double?) in PRRow(id: id, repo: "o/r", number: Int(id), title: "", url: "u\(id)", headRef: "", headSha: sha, isDraft: false, state: "OPEN", lastPushAt: 0, reviewedSha: reviewed, chatSession: chat, link: link, missedAt: missed) }
    let running = RunRow(id: 1, usKey: "A", prId: 5, trigger: "pr", mode: "first", headSha: "s", status: "running", attempts: 0, queuedAt: 0, startedAt: nil, finishedAt: nil, error: nil)
    let prs = [pr(1, "s", nil, "key", nil, nil), pr(2, "n", "s", "manual", nil, nil), pr(3, "s", "s", "key", nil, nil), pr(4, "s", nil, "related", nil, nil), pr(5, "s", nil, "key", nil, nil), pr(6, "s", nil, "key", "warp", nil), pr(7, "s", nil, "key", nil, 9)]
    check(USReviewNav.reviewAllTargets(prs, runsByPR: [5: [running]]).map(\.id) == [1, 2], "usreview view: review all new = not reviewed or new push, skipping related/running/locked/missed")
    var m8 = pr(8, "s", nil, "key", nil, nil); m8.manualReviewSha = "s"
    check(USReviewNav.reviewAllTargets([m8], runsByPR: [:]).isEmpty, "usreview view: review all new skips PRs flagged for manual review")
    let d = { (id: Int64, st: String) in DraftRow(id: id, runId: 1, usKey: "A", prId: 1, kind: "comment", severity: "nit", path: nil, line: nil, lineText: nil, body: "", skill: "", headSha: "s", status: st, edited: false, updatedAfterChat: false, githubUrl: nil, createdAt: 0) }
    let pd = { (st: String, sev: String) in DraftRow(id: 1, runId: 1, usKey: "A", prId: 1, kind: "comment", severity: sev, path: nil, line: nil, lineText: nil, body: "", skill: "", headSha: "s", status: st, edited: false, updatedAfterChat: false, githubUrl: nil, createdAt: 0) }
    check(USReviewNav.postAllPrompt([pd("open", "blocker"), pd("open", "nit"), pd("stale", "major"), pd("pending", "minor")], label: "frontend#3775")
          == "Post 2 draft (1 blocker) lên frontend#3775 thành 1 GitHub review? Kèm 1 comment đang pending. Draft đã cũ được check lại, còn cũ thì bỏ qua.",
          "usreview view: post-all prompt counts open drafts, blockers and pending; stale skipped")
    check(USReviewCLI.timeout(for: .postAll(prId: 1)) == 300 && USReviewCLI.timeout(for: .markReviewed(prId: 1)) == 60,
          "usreview cli: post-all gets a 5-minute timeout, other actions keep 60s")
    check(USReviewNav.postAllPrompt([pd("open", "nit")], label: "r#1") == "Post 1 draft lên r#1 thành 1 GitHub review?", "usreview view: post-all prompt without extras")
    check(USReviewNav.visibleDrafts([d(1, "open"), d(2, "posted"), d(3, "stale"), d(4, "dropped"), d(5, "pending")]).map(\.id) == [1, 3], "usreview view: only open and stale drafts are listed")
}
func usReviewCLI() {
    let cases: [(USReviewCLIAction, [String])] = [
        (.follow(key: "OMPBLINK-1"), ["follow", "OMPBLINK-1"]),
        (.unfollow(key: "OMPBLINK-1"), ["unfollow", "OMPBLINK-1"]),
        (.sync(key: "OMPBLINK-1"), ["sync", "OMPBLINK-1"]),
        (.link(url: "https://github.com/o/r/pull/5", key: "OMPBLINK-1"), ["link", "https://github.com/o/r/pull/5", "OMPBLINK-1"]),
        (.link(url: "https://github.com/o/r/pull/5", key: nil), ["link", "https://github.com/o/r/pull/5"]),
        (.review(target: "o/r#5", usKey: "OMPBLINK-1"), ["review", "o/r#5", "--us", "OMPBLINK-1"]),
        (.recheck(target: "o/r#5"), ["recheck", "o/r#5"]),
        (.stopRuns(pr: nil), ["stop-runs"]),
        (.stopRuns(pr: "o/r#5"), ["stop-runs", "--pr", "o/r#5"]),
        (.post(id: 7), ["draft", "7", "post"]),
        (.pending(id: 7), ["draft", "7", "pending"]),
        (.edit(id: 7, bodyFile: "/x/b.md"), ["draft", "7", "edit", "--body-file", "/x/b.md"]),
        (.drop(id: 7, reason: "dup"), ["draft", "7", "drop", "--reason", "dup"]),
        (.chat(id: 7), ["chat", "7"]),
        (.chatEnd(prId: 4), ["chat-end", "4"]),
        (.markReviewed(prId: 4), ["mark-reviewed", "4"]),
        (.postAll(prId: 4), ["post-all", "4"]),
        (.refresh(prId: 4), ["refresh", "4"]),
        (.approve(proposalId: 3), ["proposal", "3", "approve"]),
        (.reject(proposalId: 3), ["proposal", "3", "reject"]),
        (.polling(on: true), ["polling", "on"]),
        (.polling(on: false), ["polling", "off"]),
        (.dismissReopen(key: "OMPBLINK-1"), ["dismiss-reopen", "OMPBLINK-1"]),
        (.note(key: "OMPBLINK-1", text: "a b"), ["note", "OMPBLINK-1", "a b"]),
    ]
    for (a, want) in cases { check(USReviewCLI.argv(for: a) == want, "uscli argv: \(want.joined(separator: " "))") }
    check(USReviewCLI.bannerMessage(code: 0, stderr: "") == nil, "uscli banner: success has none")
    check(USReviewCLI.bannerMessage(code: 3, stderr: "draft 7 is stale") == "Dòng đã dịch chuyển — draft bị đánh dấu cũ", "uscli banner: exit 3 is stale")
    check(USReviewCLI.bannerMessage(code: 1, stderr: "warn\nOMPBLINK-9: not followed\n\n") == "Lỗi: OMPBLINK-9: not followed", "uscli banner: last stderr line behind a Vietnamese prefix")
    check(USReviewCLI.bannerMessage(code: 2, stderr: " \n") == "Lỗi: us thoát với mã 2", "uscli banner: empty stderr fallback")
    let dir = NSTemporaryDirectory() + "uscli-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let fake = dir + "/us"
    try? "#!/bin/sh\necho \"args:$*\" >&2\n[ \"$1\" = draft ] && [ \"$3\" = edit ] && cat \"$5\" >&2\nexit 3\n".write(toFile: fake, atomically: true, encoding: .utf8)
    chmod(fake, 0o755)
    let slow = dir + "/slow"
    try? "#!/bin/sh\nexec sleep 30\n".write(toFile: slow, atomically: true, encoding: .utf8)
    chmod(slow, 0o755)
    let sema = DispatchSemaphore(value: 0)
    var r1 = USCLIResult(code: -1, stderr: ""), r2 = r1, r3 = r1, r4 = r1
    let t0 = Date()
    Task.detached {
        r1 = await USReviewCLI.run(["follow", "K-1"], executable: fake)
        r2 = await USReviewCLI.edit(id: 4, body: "hello body", executable: fake)
        r3 = await USReviewCLI.run(["x"], executable: dir + "/missing")
        r4 = await USReviewCLI.run(["health"], executable: slow, timeout: 0.5)
        sema.signal()
    }
    sema.wait()
    check(r1.code == 3 && r1.stderr.contains("args:follow K-1"), "uscli run: exit code and stderr captured")
    check(r2.stderr.contains("hello body") && r2.stderr.contains("edit --body-file"), "uscli edit: body passed via file")
    let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory()))?.filter { $0.hasPrefix("us-draft-4-") } ?? []
    check(leftovers.isEmpty, "uscli edit: temp file removed")
    check(r3.code == 127, "uscli run: missing executable is 127")
    check(r4.code == 124 && r4.stderr.contains("quá thời gian") && Date().timeIntervalSince(t0) < 10, "uscli run: hung us is terminated with a timeout result")
    try? FileManager.default.removeItem(atPath: dir)
}
usReviewView(); usReviewHealth(); usReviewStore(); usReviewShortcuts(); usReviewCLI(); skillWiki(); skillStats(); todoPalette(); todoBridge(); sidebarBadge(); cronNL(); noteLinks(); dueDates(); ptyPassword(); hexAndSearch(); userPath(); liveEditor(); sqlFormat(); csvAndInsert(); jsonToTypeScript(); objectId(); timestamp()
print(failures == 0 ? "ALL TESTS PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
