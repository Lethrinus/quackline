import Foundation

/// A running or waiting job, or a run that has no jobs yet.
struct Work: Identifiable, Equatable {
    /// Why a waiting job will not start when the one before it ends.
    enum Hold { case offline, github, approval, previous }

    let id: String
    let workflow, job, branch, url, step: String
    let since: Date
    let usual: Double?
    let hold: Hold?
    /// On a runner of one's own, where jobs wait for each other; GitHub's own run side by side.
    let isOwn: Bool

    var title: String { job.isEmpty ? workflow : "\(workflow), \(job)" }
    func minutes(_ now: Date) -> Double { max(0, now.timeIntervalSince(since)) / 60 }

    var blocker: String? {
        switch hold {
        case .offline: "runner offline"
        case .github: "waiting for a GitHub runner"
        case .approval: "waiting for approval"
        case .previous: "waiting for the previous run"
        case nil: nil
        }
    }
}

struct Finished: Identifiable, Equatable {
    let id: Int
    let repo, workflow, conclusion, url: String
    let endedAt: Date
}

/// One repository: what runs, and what waits behind it.
struct Lane: Identifiable, Equatable {
    let id: String
    /// Short, unless two watched repositories share it.
    let name: String
    let isOffline: Bool
    /// How many jobs its own runners take at once.
    let slots: Int
    let running, waiting: [Work]
    var isActive: Bool { !running.isEmpty || !waiting.isEmpty }
}

struct Snapshot: Equatable {
    let at: Date
    let resetAt: Date
    let isSaving: Bool
    let trouble: Trouble?
    let lanes: [Lane]
    let finished: [Finished]
}

extension Snapshot {
    init(_ cache: Watcher.Cache, _ watched: [String], isSaving: Bool, trouble: Trouble?) {
        func short(_ repo: String) -> String { String(repo.split(separator: "/").last ?? "") }
        let shared = Dictionary(grouping: watched, by: short).filter { $0.value.count > 1 }
        func name(_ repo: String) -> String { shared[short(repo)] == nil ? short(repo) : repo }

        var finished: [Finished] = []
        lanes = watched.map { repo in
            let runs = cache.runs[repo]?.value ?? []
            let runners = (cache.runners[repo]?.value ?? nil) ?? []
            finished += runs.filter { !$0.isOpen && $0.conclusion != "skipped" }
                .map { Finished(id: $0.id, repo: name(repo), workflow: $0.workflow, conclusion: $0.conclusion, url: $0.url, endedAt: $0.updatedAt) }

            /// GitHub's machines are called ubuntu, windows and macos; a label of one's own names one's own.
            func isOwn(_ job: Job) -> Bool {
                job.labels.contains("self-hosted") || !job.labels.contains { label in ["ubuntu", "windows", "macos"].contains { label.lowercased().hasPrefix($0) } }
            }
            /// Known only where the runners may be listed and one of them fits.
            func isOffline(_ job: Job) -> Bool {
                let fitting = runners.filter { Set(job.labels).isSubset(of: $0.labels) }
                return !fitting.isEmpty && !fitting.contains(where: \.isOnline)
            }

            var (running, waiting): ([Work], [Work]) = ([], [])
            for run in runs where run.isOpen {
                let jobs = (cache.jobs["\(repo)/\(run.id)"]?.value ?? []).filter { $0.status != "completed" }
                func work(_ job: Job?, since: Date, hold: Work.Hold?, isOwn: Bool) -> Work {
                    Work(id: String(job?.id ?? run.id), workflow: run.workflow, job: job?.name ?? "", branch: run.branch, url: job.map(\.url).flatMap { $0.isEmpty ? nil : $0 } ?? run.url,
                         step: job?.step ?? "", since: since, usual: job.flatMap { cache.usual["\(repo)/\(run.workflow)"]?.minutes[$0.name] }, hold: hold, isOwn: isOwn)
                }
                for job in jobs {
                    if job.status == "in_progress" { running.append(work(job, since: job.startedAt, hold: nil, isOwn: isOwn(job))); continue }
                    // GitHub's own machines come within seconds; a longer wait has a reason.
                    let hold: Work.Hold? = job.status == "waiting" ? .approval : !isOwn(job) ? (cache.at.timeIntervalSince(job.createdAt) > 120 ? .github : nil) : isOffline(job) ? .offline : nil
                    waiting.append(work(job, since: job.createdAt, hold: hold, isOwn: isOwn(job)))
                }
                if jobs.isEmpty, run.status != "in_progress" {
                    waiting.append(work(nil, since: run.createdAt, hold: run.status == "waiting" ? .approval : run.status == "pending" ? .previous : nil, isOwn: true))
                }
            }
            running.sort { $0.since < $1.since }
            waiting.sort { $0.since < $1.since }
            return Lane(id: repo, name: name(repo), isOffline: !runners.isEmpty && !runners.contains(where: \.isOnline),
                        slots: max(runners.filter(\.isOnline).count, running.filter(\.isOwn).count, 1), running: running, waiting: waiting)
        }
        self.finished = Array(finished.sorted { $0.endedAt > $1.endedAt }.prefix(3))
        (at, resetAt, self.isSaving, self.trouble) = (cache.at, cache.resetAt, isSaving, trouble)
    }
}

/// One job on a lane's time strip, in minutes from now.
struct Segment: Identifiable, Equatable {
    enum Kind { case running, late, queued, blocked }
    let work: Work
    let kind: Kind
    let start, end: Double
    var row: Int
    var id: String { work.id }
    var isGuess: Bool { work.usual == nil }
}

extension Lane {
    /// Minutes, for a job never seen to finish.
    static let guess = 4.0
    static let rows = 5

    /// What runs now, then what follows on the first runner to come free.
    func segments(_ now: Date) -> [Segment] {
        var free: [Double] = []
        var all: [Segment] = []
        for work in running {
            let ran = work.minutes(now)
            let left = (work.usual ?? ran + Lane.guess) - ran
            let end = left <= 0 ? 1.2 : max(left, 0.4)
            all.append(Segment(work: work, kind: left <= 0 ? .late : .running, start: -ran, end: end, row: 0))
            if work.isOwn { free.append(end) }
        }
        free += Array(repeating: 0, count: max(0, slots - free.count))
        for work in waiting {
            let length = max(work.usual ?? Lane.guess, 0.5)
            guard work.isOwn, work.hold == nil, let next = free.indices.min(by: { free[$0] < free[$1] }) else {
                // It starts on its own, or nobody knows when: behind the first to end.
                let start = work.isOwn ? free.min() ?? 0 : 0
                all.append(Segment(work: work, kind: work.hold == nil ? .queued : .blocked, start: start, end: start + length, row: 0))
                continue
            }
            all.append(Segment(work: work, kind: .queued, start: free[next], end: free[next] + length, row: 0))
            free[next] += length
        }
        // The fewest rows in which nothing overlaps.
        var ends: [Double] = []
        for at in all.indices {
            let row = ends.firstIndex { $0 <= all[at].start + 0.001 } ?? ends.count
            if row == ends.count { ends.append(0) }
            ends[row] = all[at].end
            all[at].row = row
        }
        return all.filter { $0.row < Lane.rows }
    }

    /// Minutes until the lane is empty, leaving out what cannot start. When a running job is past
    /// its usual length nobody knows its end: then this is only the work behind it.
    func clearsIn(_ now: Date) -> (minutes: Double, isAtLeast: Bool)? {
        let all = segments(now).filter { $0.kind != .blocked }
        guard let end = all.map(\.end).max() else { return nil }
        guard let late = all.filter({ $0.kind == .late }).map(\.end).max() else { return (end, false) }
        return end > late ? (end - late, true) : nil
    }
}

func spell(_ minutes: Double) -> String {
    if minutes < 1 { return "\(max(0, Int(minutes * 60))) s" }
    if minutes < 60 { return "\(Int(minutes)) min" }
    let hours = Int(minutes) / 60
    return hours < 24 ? "\(hours) h \(Int(minutes) % 60) min" : "\(hours / 24) d"
}
