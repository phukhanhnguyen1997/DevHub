import Foundation

/// Every US Review action DevHub performs; each maps to one `us` CLI invocation.
enum USReviewCLIAction: Equatable {
    case follow(key: String)
    case unfollow(key: String)
    case sync(key: String)
    case link(url: String, key: String?)
    case review(target: String, usKey: String?)
    case recheck(target: String)
    case stopRuns(pr: String?)
    case post(id: Int64)
    case pending(id: Int64)
    case edit(id: Int64, bodyFile: String)
    case drop(id: Int64, reason: String)
    case chat(id: Int64)
    case chatEnd(prId: Int64)
    case markReviewed(prId: Int64)
    case postAll(prId: Int64)
    case refresh(prId: Int64)
    case approve(proposalId: Int64)
    case reject(proposalId: Int64)
    case polling(on: Bool)
    case dismissReopen(key: String)
    case note(key: String, text: String)
}

struct USCLIResult: Equatable {
    var code: Int32
    var stderr: String
    var stdout = ""
    var ok: Bool { code == 0 }
}

enum USReviewCLI {
    static let staleMessage = "Dòng đã dịch chuyển — draft bị đánh dấu cũ"
    static var defaultPath: String { NSHomeDirectory() + "/.local/bin/us" }

    static func argv(for action: USReviewCLIAction) -> [String] {
        switch action {
        case .follow(let k): return ["follow", k]
        case .unfollow(let k): return ["unfollow", k]
        case .sync(let k): return ["sync", k]
        case .link(let url, let key): return ["link", url] + (key.map { [$0] } ?? [])
        case .review(let t, let us): return ["review", t] + (us.map { ["--us", $0] } ?? [])
        case .recheck(let t): return ["recheck", t]
        case .stopRuns(let pr): return ["stop-runs"] + (pr.map { ["--pr", $0] } ?? [])
        case .post(let id): return ["draft", String(id), "post"]
        case .pending(let id): return ["draft", String(id), "pending"]
        case .edit(let id, let file): return ["draft", String(id), "edit", "--body-file", file]
        case .drop(let id, let reason): return ["draft", String(id), "drop", "--reason", reason]
        case .chat(let id): return ["chat", String(id)]
        case .chatEnd(let id): return ["chat-end", String(id)]
        case .markReviewed(let id): return ["mark-reviewed", String(id)]
        case .postAll(let id): return ["post-all", String(id)]
        case .refresh(let id): return ["refresh", String(id)]
        case .approve(let id): return ["proposal", String(id), "approve"]
        case .reject(let id): return ["proposal", String(id), "reject"]
        case .polling(let on): return ["polling", on ? "on" : "off"]
        case .dismissReopen(let k): return ["dismiss-reopen", k]
        case .note(let k, let text): return ["note", k, text]
        }
    }

    /// Text for the inline banner; nil on success. Exit 3 is a stale draft. Engine stderr stays as-is (English) behind a Vietnamese prefix.
    static func bannerMessage(code: Int32, stderr: String) -> String? {
        if code == 0 { return nil }
        if code == 3 { return staleMessage }
        let line = stderr.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty }
        return "Lỗi: " + (line ?? "us thoát với mã \(code)")
    }

    static let defaultTimeout: TimeInterval = 60

    static func run(_ args: [String], executable: String = defaultPath, timeout: TimeInterval = defaultTimeout) async -> USCLIResult {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                cont.resume(returning: runSync(args, executable: executable, timeout: timeout))
            }
        }
    }

    /// post-all makes one GitHub call per draft, so a big PR needs more than the default minute.
    static func timeout(for action: USReviewCLIAction) -> TimeInterval {
        if case .postAll = action { return 300 }
        return defaultTimeout
    }

    static func run(_ action: USReviewCLIAction, executable: String = defaultPath, timeout: TimeInterval? = nil) async -> USCLIResult {
        await run(argv(for: action), executable: executable, timeout: timeout ?? Self.timeout(for: action))
    }

    /// Writes the body to a temp file for `draft <id> edit --body-file`, runs it, then removes the file.
    static func edit(id: Int64, body: String, executable: String = defaultPath) async -> USCLIResult {
        let file = NSTemporaryDirectory() + "us-draft-\(id)-\(UUID().uuidString).md"
        do { try body.write(toFile: file, atomically: true, encoding: .utf8) }
        catch { return USCLIResult(code: 1, stderr: "Không ghi được nội dung draft: \(error.localizedDescription)") }
        defer { try? FileManager.default.removeItem(atPath: file) }
        return await run(.edit(id: id, bodyFile: file), executable: executable)
    }

    private static func runSync(_ args: [String], executable: String, timeout: TimeInterval) -> USCLIResult {
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            return USCLIResult(code: 127, stderr: "Không tìm thấy us CLI tại \(executable)")
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = args
        p.environment = UserEnv.env
        let err = Pipe(), out = Pipe()
        p.standardError = err
        p.standardOutput = out
        do { try p.run() } catch { return USCLIResult(code: 126, stderr: error.localizedDescription) }
        var timedOut = false
        let lock = NSLock()
        let killer = DispatchWorkItem {
            lock.lock(); timedOut = true; lock.unlock()
            p.terminate()
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        // Drain stdout on its own thread so neither pipe can fill and stall the child.
        var outData = Data()
        let drained = DispatchGroup()
        drained.enter()
        DispatchQueue.global().async { outData = out.fileHandleForReading.readDataToEndOfFile(); drained.leave() }
        let data = err.fileHandleForReading.readDataToEndOfFile()
        drained.wait()
        p.waitUntilExit()
        killer.cancel()
        lock.lock(); let didTimeOut = timedOut; lock.unlock()
        if didTimeOut { return USCLIResult(code: 124, stderr: "us quá thời gian \(Int(timeout))s nên đã bị dừng") }
        return USCLIResult(code: p.terminationStatus, stderr: String(decoding: data, as: UTF8.self), stdout: String(decoding: outData, as: UTF8.self))
    }
}
