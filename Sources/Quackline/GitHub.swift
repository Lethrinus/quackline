import Foundation

/// Why nothing can be read, in the words the window shows.
enum Trouble: Error, Equatable {
    case noTool, signedOut, other(String)

    var text: String {
        switch self {
        case .noTool: "Quackline reads GitHub through its command line tool, gh, which is not installed."
        case .signedOut: "The GitHub command line tool is not signed in."
        case .other(let text): text
        }
    }

    /// The command that puts it right.
    var remedy: String? {
        switch self {
        case .noTool: "brew install gh && gh auth login"
        case .signedOut: "gh auth login"
        case .other: nil
        }
    }
}

struct Answer {
    var status = 0
    var body = Data()
    var etag: String?
    var limit, remaining: Int?
    var resetAt: Date?
    var trouble: Trouble?
}

/// Asks GitHub through `gh`, which keeps the token to itself.
struct GitHub {
    var tool = GitHub.find()

    static func find() -> String? {
        let home = NSHomeDirectory()
        return ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/opt/local/bin/gh", "\(home)/.local/bin/gh", "\(home)/bin/gh"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func get(_ path: String, etag: String?) async -> Answer {
        guard let tool else { return Answer(trouble: .noTool) }
        return await withCheckedContinuation { done in
            DispatchQueue.global(qos: .utility).async { done.resume(returning: GitHub.run(tool, path, etag)) }
        }
    }

    private static func run(_ tool: String, _ path: String, _ etag: String?) -> Answer {
        let task = Process()
        let (out, complaint) = (Pipe(), Pipe())
        task.executableURL = URL(fileURLWithPath: tool)
        // A "304 not modified" answer does not count against the hourly limit.
        task.arguments = ["api", "-i", path] + (etag.map { ["-H", "If-None-Match: \($0)"] } ?? [])
        task.environment = ProcessInfo.processInfo.environment.merging(["GH_PROMPT_DISABLED": "1", "NO_COLOR": "1"]) { $1 }
        task.standardOutput = out
        task.standardError = complaint
        do { try task.run() } catch { return Answer(trouble: .noTool) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20) { if task.isRunning { task.terminate() } }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let why = String(decoding: complaint.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        task.waitUntilExit()
        return read(data, why)
    }

    /// Headers, an empty line, then the body.
    static func read(_ data: Data, _ why: String) -> Answer {
        let cut = data.range(of: Data("\r\n\r\n".utf8)) ?? data.range(of: Data("\n\n".utf8))
        let lines = String(decoding: data[..<(cut?.lowerBound ?? data.endIndex)], as: UTF8.self).split(whereSeparator: \.isNewline)
        var answer = Answer(status: lines.first.flatMap { $0.hasPrefix("HTTP/") ? Int($0.split(separator: " ").dropFirst().first ?? "") : nil } ?? 0)
        if let cut { answer.body = data[cut.upperBound...] }
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch line[..<colon].lowercased() {
            case "etag": answer.etag = value
            case "x-ratelimit-limit": answer.limit = Int(value)
            case "x-ratelimit-remaining": answer.remaining = Int(value)
            case "x-ratelimit-reset": answer.resetAt = Double(value).map(Date.init(timeIntervalSince1970:))
            default: break
            }
        }
        if answer.status == 401 || (answer.status == 0 && why.contains("gh auth login")) {
            answer.trouble = .signedOut
        } else if answer.status == 0 {
            answer.trouble = .other(why.split(whereSeparator: \.isNewline).first.map(String.init) ?? "GitHub did not answer")
        }
        return answer
    }
}
