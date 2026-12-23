import Foundation

struct Run: Codable, Equatable {
    let id: Int
    let workflow, status, conclusion, branch, url: String
    let createdAt, startedAt, updatedAt: Date
    var isOpen: Bool { status != "completed" }
}

struct Job: Codable, Equatable {
    let id: Int
    let name, status, conclusion, step, url: String
    let labels: [String]
    let createdAt, startedAt: Date
    let endedAt: Date?
}

struct Runner: Codable, Equatable {
    let name: String
    let isOnline: Bool
    let labels: [String]
}

/// A repository the person can watch.
struct Choice: Codable, Equatable, Identifiable {
    let name: String
    let isArchived: Bool
    var id: String { name }
}

/// Keeps what GitHub said and asks again only when it is due.
actor Watcher {
    struct Held<Value: Codable>: Codable { var at: Date; var etag: String?; var value: Value }
    struct Usual: Codable { var at: Date; var minutes: [String: Double] }
    struct Cache: Codable {
        var version = 1
        var at = Date.distantPast
        var choices: [String: Held<[Choice]>] = [:]
        var runs: [String: Held<[Run]>] = [:]
        var jobs: [String: Held<[Job]>] = [:]
        var runners: [String: Held<[Runner]?>] = [:]
        /// How long each job of a workflow usually takes.
        var usual: [String: Usual] = [:]
        var limit: Int?
        var remaining: Int?
        var resetAt = Date.distantPast
    }

    private(set) var cache = Cache()
    private var trouble: Trouble?
    private let ask: (String, String?) async -> Answer
    private let file: URL?
    private let clock: () -> Date

    init(file: URL? = nil, clock: @escaping () -> Date = Date.init, ask: @escaping (String, String?) async -> Answer) {
        (self.file, self.clock, self.ask) = (file, clock, ask)
        if let file, let data = try? Data(contentsOf: file), let kept = try? JSONDecoder().decode(Cache.self, from: data), kept.version == cache.version { cache = kept }
    }

    static let recent = 10

    /// The last fifth of the hourly requests is left to the person's other work.
    var isSaving: Bool {
        guard let limit = cache.limit, let remaining = cache.remaining else { return false }
        return remaining < limit / 5 && clock() < cache.resetAt
    }

    /// Every repository the person can see, the ones pushed to last first.
    func choices() async -> [Choice] {
        await pull(\.choices, "user/repos?sort=pushed&per_page=100", every: 30 * 60, Reply.choices) ?? []
    }

    /// The repository's name as GitHub writes it, when the person can see it.
    func find(_ repo: String) async -> String? {
        struct One: Decodable { let full_name: String }
        let answer = await ask("repos/\(repo)", nil)
        count(answer)
        return answer.status == 200 ? try? JSONDecoder().decode(One.self, from: answer.body).full_name : nil
    }

    /// `chosen` nil: the ones pushed to last.
    func refresh(_ chosen: [String]?, isPressed: Bool = false) async -> Snapshot {
        trouble = nil
        let watched: [String] = if let chosen { chosen } else { await choices().filter { !$0.isArchived }.prefix(Watcher.recent).map(\.name) }
        if !isSaving, trouble == nil {
            await withTaskGroup(of: Void.self) { group in
                for (at, repo) in watched.enumerated() {
                    if at >= 8 { await group.next() }
                    group.addTask { await self.refresh(repo, isPressed) }
                }
            }
            if trouble == nil { cache.at = clock() }
            forget(except: watched)
            if let file {
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? JSONEncoder().encode(cache).write(to: file, options: .atomic)
            }
        }
        return Snapshot(cache, watched, isSaving: isSaving, trouble: trouble)
    }

    private func refresh(_ repo: String, _ isPressed: Bool) async {
        let isWarm = (cache.runs[repo]?.value ?? []).contains { $0.isOpen || clock().timeIntervalSince($0.updatedAt) < 15 * 60 }
        let runs = await pull(\.runs, repo, "repos/\(repo)/actions/runs?per_page=20", every: isWarm ? 0 : 55, Reply.runs) ?? []
        guard trouble == nil else { return }
        // Only an administrator may list a repository's runners; without them the rest still shows.
        _ = await pull(\.runners, repo, "repos/\(repo)/actions/runners", every: 55, Reply.runners)
        for run in runs where run.isOpen {
            _ = await pull(\.jobs, "\(repo)/\(run.id)", "repos/\(repo)/actions/runs/\(run.id)/jobs?per_page=100", every: isPressed ? 0 : 40, Reply.jobs)
            await learn(repo, run.workflow, runs)
        }
    }

    /// The usual length of each job: the median of the workflow's last three good runs.
    private func learn(_ repo: String, _ workflow: String, _ runs: [Run]) async {
        let key = "\(repo)/\(workflow)"
        guard clock().timeIntervalSince(cache.usual[key]?.at ?? .distantPast) > 6 * 3600 else { return }
        cache.usual[key] = Usual(at: clock(), minutes: cache.usual[key]?.minutes ?? [:])
        var took: [String: [Double]] = [:]
        for run in runs.filter({ $0.workflow == workflow && $0.conclusion == "success" }).prefix(3) {
            let answer = await ask("repos/\(repo)/actions/runs/\(run.id)/jobs?per_page=100", nil)
            count(answer)
            for job in (try? Reply.jobs(answer.body)) ?? [] {
                guard job.conclusion == "success", let ended = job.endedAt, ended.timeIntervalSince(job.startedAt) > 3 else { continue }
                took[job.name, default: []].append(ended.timeIntervalSince(job.startedAt) / 60)
            }
        }
        for (name, all) in took { cache.usual[key]?.minutes[name] = all.sorted()[all.count / 2] }
    }

    private func count(_ answer: Answer) {
        if let limit = answer.limit { cache.limit = limit }
        if let remaining = answer.remaining { cache.remaining = remaining }
        if let resetAt = answer.resetAt { cache.resetAt = resetAt }
    }

    private func pull<Value>(_ shelf: WritableKeyPath<Cache, [String: Held<Value>]>, _ path: String, every: TimeInterval, _ read: (Data) throws -> Value) async -> Value? {
        await pull(shelf, path, path, every: every, read)
    }

    /// Reads one path again when what is held is older than `every` seconds.
    private func pull<Value>(_ shelf: WritableKeyPath<Cache, [String: Held<Value>]>, _ key: String, _ path: String, every: TimeInterval, _ read: (Data) throws -> Value) async -> Value? {
        let held = cache[keyPath: shelf][key]
        if let held, clock().timeIntervalSince(held.at) < every { return held.value }
        let answer = await ask(path, held?.etag)
        count(answer)
        switch answer.status {
        case 200:
            if let value = try? read(answer.body) { cache[keyPath: shelf][key] = Held(at: clock(), etag: answer.etag, value: value) } else { trouble = .other("GitHub's answer was not understood") }
        case 304: cache[keyPath: shelf][key]?.at = clock()
        // Not there, or not for this person: ask again in half an hour. A 403 with no requests
        // left is GitHub slowing us down, and what is held stays.
        case 404, 403 where path.hasSuffix("/runners") && answer.remaining ?? 1 > 0:
            if let nothing = Reply.nothing(Value.self) { cache[keyPath: shelf][key] = Held(at: clock().addingTimeInterval(30 * 60), etag: nil, value: nothing) }
        default: trouble = answer.trouble ?? .other("GitHub answered \(answer.status)")
        }
        return cache[keyPath: shelf][key]?.value
    }

    private func forget(except watched: [String]) {
        cache.runs = cache.runs.filter { watched.contains($0.key) }
        cache.runners = cache.runners.filter { watched.contains($0.key) }
        let open = Set(cache.runs.flatMap { repo, held in held.value.filter(\.isOpen).map { "\(repo)/\($0.id)" } })
        cache.jobs = cache.jobs.filter { open.contains($0.key) }
    }
}

/// GitHub's answers, reduced to what is shown.
enum Reply {
    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    static func nothing<Value>(_: Value.Type) -> Value? {
        if Value.self == [Runner]?.self { return ([Runner]?.none as! Value) }
        return [Run]() as? Value ?? [Job]() as? Value ?? [Choice]() as? Value
    }

    static func choices(_ data: Data) throws -> [Choice] {
        struct One: Decodable { let fullName: String; let archived: Bool }
        return try decoder.decode([One].self, from: data).map { Choice(name: $0.fullName, isArchived: $0.archived) }
    }

    static func runs(_ data: Data) throws -> [Run] {
        struct All: Decodable { let workflowRuns: [One] }
        struct One: Decodable {
            let id: Int, name: String?, status: String?, conclusion: String?, headBranch: String?, htmlUrl: String
            let createdAt: Date, runStartedAt: Date?, updatedAt: Date
        }
        return try decoder.decode(All.self, from: data).workflowRuns.map {
            Run(id: $0.id, workflow: $0.name ?? "", status: $0.status ?? "", conclusion: $0.conclusion ?? "", branch: $0.headBranch ?? "", url: $0.htmlUrl,
                createdAt: $0.createdAt, startedAt: $0.runStartedAt ?? $0.createdAt, updatedAt: $0.updatedAt)
        }
    }

    static func jobs(_ data: Data) throws -> [Job] {
        struct All: Decodable { let jobs: [One] }
        struct Step: Decodable { let name: String, status: String }
        struct One: Decodable {
            let id: Int, name: String, status: String, conclusion: String?, htmlUrl: String?, labels: [String]?, steps: [Step]?
            let createdAt: Date?, startedAt: Date?, completedAt: Date?
        }
        return try decoder.decode(All.self, from: data).jobs.map { job in
            Job(id: job.id, name: job.name, status: job.status, conclusion: job.conclusion ?? "", step: job.steps?.first { $0.status == "in_progress" }?.name ?? "", url: job.htmlUrl ?? "",
                labels: job.labels ?? [], createdAt: job.createdAt ?? job.startedAt ?? Date(), startedAt: job.startedAt ?? job.createdAt ?? Date(), endedAt: job.completedAt)
        }
    }

    static func runners(_ data: Data) throws -> [Runner]? {
        struct All: Decodable { let runners: [One] }
        struct Label: Decodable { let name: String }
        struct One: Decodable { let name: String, status: String, labels: [Label] }
        return try decoder.decode(All.self, from: data).runners.map { Runner(name: $0.name, isOnline: $0.status == "online", labels: $0.labels.map(\.name)) }
    }
}
