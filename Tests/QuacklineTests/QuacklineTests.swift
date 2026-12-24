import XCTest
@testable import Quackline

final class QuacklineTests: XCTestCase {
    static let now = Date(timeIntervalSince1970: 1_790_000_000)

    /// Answers paths from a table and counts what was asked.
    final class FakeGitHub: @unchecked Sendable {
        var pages: [String: Answer] = [:]
        var asked: [String] = []
        let lock = NSLock()
        func page(_ path: String, _ json: String, status: Int = 200, remaining: Int = 4000) {
            pages[path] = Answer(status: status, body: Data(json.utf8), etag: "one", limit: 5000, remaining: remaining, resetAt: now.addingTimeInterval(600))
        }
        func ask(_ path: String, _ etag: String?) async -> Answer {
            lock.withLock { asked.append(path); return pages[path] ?? Answer(status: 404, remaining: 4000) }
        }
    }

    func time(_ minutesAgo: Double) -> String { ISO8601DateFormatter().string(from: Self.now.addingTimeInterval(-minutesAgo * 60)) }
    func run(_ id: Int, _ status: String, _ conclusion: String = "", ago: Double = 5) -> String {
        #"{"id":\#(id),"name":"CI","status":"\#(status)","conclusion":\#(conclusion.isEmpty ? "null" : "\"\(conclusion)\""),"head_branch":"main","html_url":"https://github.com/r/\#(id)","created_at":"\#(time(ago))","run_started_at":"\#(time(ago))","updated_at":"\#(time(ago - 1))"}"#
    }
    func job(_ id: Int, _ name: String, _ status: String, _ label: String, ago: Double, took: Double? = nil) -> String {
        #"{"id":\#(id),"name":"\#(name)","status":"\#(status)","conclusion":\#(took == nil ? "null" : "\"success\""),"labels":["\#(label)"],"steps":[],"created_at":"\#(time(ago))","started_at":"\#(time(ago))","completed_at":\#(took.map { "\"\(time(ago - $0))\"" } ?? "null")}"#
    }

    /// One repository with its own runners: one job running, two waiting, ten minutes each.
    func own(runners: String, waiting: String = "queued") -> FakeGitHub {
        let github = FakeGitHub()
        github.page("repos/a/r/actions/runs?per_page=20", "{\"workflow_runs\":[\(run(1, "in_progress", ago: 4)),\(run(2, "queued", ago: 3)),\(run(3, "queued", ago: 2)),\(run(9, "completed", "success", ago: 90))]}")
        github.page("repos/a/r/actions/runs/1/jobs?per_page=100", "{\"jobs\":[\(job(11, "build", "in_progress", "my-box", ago: 4))]}")
        github.page("repos/a/r/actions/runs/2/jobs?per_page=100", "{\"jobs\":[\(job(21, "build", waiting, "my-box", ago: 3))]}")
        github.page("repos/a/r/actions/runs/3/jobs?per_page=100", "{\"jobs\":[\(job(31, "build", waiting, "my-box", ago: 2))]}")
        github.page("repos/a/r/actions/runs/9/jobs?per_page=100", "{\"jobs\":[\(job(91, "build", "completed", "my-box", ago: 90, took: 10))]}")
        github.page("repos/a/r/actions/runners", "{\"runners\":[\(runners)]}")
        return github
    }
    func runner(_ name: String, _ status: String) -> String { #"{"name":"\#(name)","status":"\#(status)","labels":[{"name":"self-hosted"},{"name":"my-box"}]}"# }
    func watcher(_ github: FakeGitHub, _ clock: @escaping () -> Date = { now }) -> Watcher { Watcher(clock: clock, ask: github.ask) }

    func testJobsOnOneRunnerWaitForEachOther() async {
        let lane = await watcher(own(runners: runner("one", "online"))).refresh(["a/r"]).lanes[0]
        XCTAssertEqual(lane.name, "r")
        XCTAssertEqual(lane.running.count, 1)
        let all = lane.segments(Self.now)
        XCTAssertEqual(all.map(\.kind), [.running, .queued, .queued])
        XCTAssertEqual(all.map(\.row), [0, 0, 0])
        XCTAssertEqual(all.map(\.end), [6, 16, 26], "ten minutes each, four of the first already gone")
        XCTAssertEqual(lane.clearsIn(Self.now)?.minutes, 26)
    }

    func testASecondRunnerSharesTheQueue() async {
        let lane = await watcher(own(runners: runner("one", "online") + "," + runner("two", "online"))).refresh(["a/r"]).lanes[0]
        let all = lane.segments(Self.now)
        XCTAssertEqual(all.map(\.start), [-4, 0, 6])
        XCTAssertEqual(all.map(\.row), [0, 1, 0])
        XCTAssertEqual(lane.clearsIn(Self.now)?.minutes, 16)
    }

    func testAnOfflineRunnerHoldsItsJobs() async {
        let snapshot = await watcher(own(runners: runner("one", "offline"))).refresh(["a/r"])
        XCTAssertEqual(snapshot.lanes[0].waiting.map(\.hold), [.offline, .offline])
        XCTAssertTrue(snapshot.lanes[0].isOffline)
    }

    func testGitHubsOwnMachinesWorkSideBySide() async {
        let github = FakeGitHub()
        github.page("repos/a/r/actions/runs?per_page=20", "{\"workflow_runs\":[\(run(1, "in_progress"))]}")
        github.page("repos/a/r/actions/runs/1/jobs?per_page=100", "{\"jobs\":[\(job(1, "test", "in_progress", "ubuntu-latest", ago: 1)),\(job(2, "lint", "queued", "ubuntu-latest", ago: 0.5)),\(job(3, "mac", "queued", "macos-15", ago: 9)),\(job(4, "ship", "waiting", "ubuntu-latest", ago: 1))]}")
        let lane = await watcher(github).refresh(["a/r"]).lanes[0]
        XCTAssertEqual(lane.waiting.map(\.hold), [.github, .approval, nil])
        XCTAssertEqual(lane.segments(Self.now).map(\.start), [-1, 0, 0, 0])
    }

    func testKeepsWhatItHasWhenGitHubSlowsDown() async {
        let github = own(runners: runner("one", "online"))
        var now = Self.now
        let watcher = watcher(github, { now })
        _ = await watcher.refresh(["a/r"])
        now += 60
        for path in github.pages.keys { github.page(path, "", status: 403, remaining: 0) }
        let slowed = await watcher.refresh(["a/r"])
        XCTAssertEqual(slowed.lanes[0].waiting.count, 2)
        XCTAssertNotNil(slowed.trouble)
        XCTAssertEqual(slowed.at, Self.now, "the age of what is shown")
        let before = github.asked.count
        let saving = await watcher.refresh(["a/r"])
        XCTAssertTrue(saving.isSaving)
        XCTAssertEqual(github.asked.count, before, "asks nothing until the hour is over")
    }

    func testWatchesTheLastPushedWhenNothingIsChosen() async {
        let github = FakeGitHub()
        github.page("user/repos?sort=pushed&per_page=100", "[" + (0..<14).map { #"{"full_name":"\#($0 % 2 == 0 ? "a" : "b")/\#($0 < 2 ? "same" : "r\($0)")","archived":\#($0 == 3)}"# }.joined(separator: ",") + "]")
        let lanes = await watcher(github).refresh(nil).lanes
        XCTAssertEqual(lanes.count, 10)
        XCTAssertFalse(lanes.contains { $0.id == "b/r3" }, "archived")
        XCTAssertEqual(lanes.prefix(3).map(\.name), ["a/same", "b/same", "r2"])
    }

    func testReadsWhatTheToolPrints() async {
        let github = GitHub(tool: Bundle.module.path(forResource: "fake-gh", ofType: "sh"))
        let first = await github.get("repos/a/r", etag: nil)
        XCTAssertEqual(first.status, 200)
        XCTAssertEqual(first.remaining, 4001)
        XCTAssertEqual(String(decoding: first.body, as: UTF8.self), #"{"a":"b\n\nc"}"#)
        let second = await github.get("repos/a/r", etag: first.etag)
        XCTAssertEqual(second.status, 304)
        let out = await github.get("signed-out", etag: nil)
        XCTAssertEqual(out.trouble, .signedOut)
        let none = await GitHub(tool: nil).get("x", etag: nil)
        XCTAssertEqual(none.trouble, .noTool)
    }

    @MainActor func testTheMenuBarCountsOnlyWhatTheWindowDoesNotShow() {
        func counts(_ running: Int, _ waiting: Int, isShown: Bool, isPinned: Bool = true) -> [Int] {
            App.counts(running: running, waiting: waiting, isShown: isShown, isPinned: isPinned).map(\.count)
        }
        XCTAssertEqual(counts(1, 3, isShown: true), [])
        XCTAssertEqual(counts(1, 3, isShown: false), [1, 3])
        XCTAssertEqual(counts(0, 3, isShown: false), [3])
        XCTAssertEqual(counts(0, 0, isShown: false), [])
        XCTAssertEqual(counts(1, 3, isShown: true, isPinned: false), [1, 3], "it may be behind other windows")
    }
}
