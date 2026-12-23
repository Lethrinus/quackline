import AppKit
import XCTest
@testable import Quackline

@MainActor class FlockTests: XCTestCase {
    /// The same tests run again below with Reduce Motion on.
    var isStill: Bool { false }
    override func setUp() async throws { Motion.pretended = isStill }
    override func tearDown() async throws { Motion.pretended = nil }

    func flock(width: CGFloat, waiting: Int) -> (Flock, NSPanel) {
        _ = NSApplication.shared
        let board = NSPanel(contentRect: NSRect(x: 300, y: 100, width: width, height: 34), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        board.alphaValue = 0
        board.orderFrontRegardless()
        let flock = Flock(board: board)
        flock.isKept = false
        flock.place = .window
        flock.count(running: 1, waiting: waiting)
        return (flock, board)
    }

    func testTheLineStaysOnTheEdge() throws {
        for (width, waiting) in [(130.0, 5), (157, 1), (157, 9), (348, 0), (348, 4), (348, 30)] {
            let (flock, board) = flock(width: width, waiting: waiting)
            defer { flock.place = .nowhere; board.orderOut(nil) }
            let duck = try XCTUnwrap(flock.duck)
            XCTAssertEqual(flock.ducklings.count, min(waiting, Flock.room(width, dot: 2)))
            for _ in 0..<200 {
                flock.walk()
                let all = ([duck] + flock.ducklings).map(flock.offset)
                for x in all { XCTAssertTrue((26.9...width - 26.9).contains(x), "\(x) of \(width)") }
                for (one, next) in zip(all, all.dropFirst()) { XCTAssertGreaterThan(abs(one - next), 20, "they stand apart at \(width)") }
                // Behind the duck, not in front of it.
                if let first = flock.ducklings.first { XCTAssertEqual(first.x > duck.x, duck.isLeft) }
            }
        }
    }

    /// What the app does when the window turns from small to large and back, its right edge staying.
    func testTheLineKeepsItsPlaceWhileTheWindowGrows() throws {
        let (flock, board) = flock(width: 157, waiting: 5)
        defer { flock.place = .nowhere; board.orderOut(nil) }
        let duck = try XCTUnwrap(flock.duck)
        func resize(to width: CGFloat) {
            let old = board.frame
            flock.make(room: width, moved: old.width - width)
            board.setFrame(NSRect(x: old.maxX - width, y: old.minY, width: width, height: 34), display: false)
            flock.follow(moved: old.width - width)
        }
        for _ in 0..<20 {
            for _ in 0..<Int.random(in: 0...3) { flock.walk() }
            let before = board.frame.minX + flock.offset(duck)
            let hadRoom = flock.offset(duck) + 191 - 28 - 21 * 4 > 27 && !duck.isLeft
            resize(to: 348)
            if hadRoom { XCTAssertEqual(board.frame.minX + flock.offset(duck), before, accuracy: 0.1) }
            XCTAssertEqual(flock.ducklings.count, 5)
            for _ in 0..<Int.random(in: 0...3) { flock.walk() }
            resize(to: 157)
            let all = ([duck] + flock.ducklings).map(flock.offset)
            XCTAssertEqual(all.count, 1 + Flock.room(157, dot: 2))
            for x in all { XCTAssertTrue((26.9...130.1).contains(x), "\(x)") }
            for (one, next) in zip(all, all.dropFirst()) { XCTAssertGreaterThan(abs(one - next), 20) }
        }
    }

    func testTwoClicksSendTheLineToTheMenuBarAndBack() async throws {
        let (flock, board) = flock(width: 157, waiting: 5)
        defer { flock.place = .nowhere; board.orderOut(nil) }
        flock.sent = { flock.place = flock.place == .window ? .menuBar : .window }
        func arrive() async throws {
            for _ in 0..<40 where flock.stage == nil { try await Task.sleep(for: .milliseconds(100)) }
            XCTAssertNil(flock.sky)
        }
        flock.clicked(1)
        XCTAssertEqual(flock.place, .window, "one click only makes it quack")
        if !Motion.isStill { XCTAssertNotNil(flock.duck?.layer.animation(forKey: "film")) }
        flock.clicked(2)
        XCTAssertEqual(flock.place, .menuBar)
        XCTAssertEqual(flock.sky == nil, Motion.isStill, "it flies there")
        try await arrive()
        let bar = try XCTUnwrap(flock.stage), screen = try XCTUnwrap(NSScreen.screens.first)
        XCTAssertEqual(bar.frame.maxY, screen.frame.maxY)
        XCTAssertFalse(bar.ignoresMouseEvents)
        XCTAssertEqual(flock.nest?.ignoresMouseEvents, true, "the ducklings let clicks through")
        XCTAssertEqual(flock.ducklings.count, 5)
        XCTAssertTrue(try flock.track.contains(XCTUnwrap(flock.duck).x))
        flock.clicked(2)
        XCTAssertEqual(flock.sky == nil, Motion.isStill, "and back")
        try await arrive()
        XCTAssertEqual(flock.place, .window)
        XCTAssertNil(flock.nest)
        XCTAssertEqual(flock.ducklings.count, Flock.room(157, dot: 2))
        XCTAssertTrue(try (26.9...130.1).contains(flock.offset(XCTUnwrap(flock.duck))))
    }

    /// The window's size is no business of a duck in the menu bar.
    func testTheDuckInTheMenuBarStaysPutWhenTheWindowOpens() throws {
        let (flock, board) = flock(width: 157, waiting: 5)
        defer { flock.place = .nowhere; board.orderOut(nil) }
        flock.place = .nowhere
        flock.place = .menuBar
        let duck = try XCTUnwrap(flock.duck)
        func onScreen() -> CGFloat { flock.stage!.frame.minX + duck.layer.superlayer!.position.x + duck.x }
        let (before, track) = (onScreen(), flock.track)
        for width in [348.0, 157] {
            let old = board.frame
            flock.make(room: width, moved: old.width - width)
            board.setFrame(NSRect(x: old.maxX - width, y: old.minY, width: width, height: 34), display: false)
            flock.follow(moved: old.width - width)
            XCTAssertEqual(onScreen(), before, accuracy: 0.1)
            XCTAssertEqual(flock.track, track)
        }
    }

    /// Behind the camera nobody could see it, or click it to call it back.
    func testTheDuckNeverStopsBehindTheCamera() throws {
        let (flock, board) = flock(width: 157, waiting: 5)
        defer { flock.place = .nowhere; board.orderOut(nil) }
        flock.place = .nowhere
        flock.place = .menuBar
        let screen = try XCTUnwrap(NSScreen.screens.first)
        guard let left = screen.auxiliaryTopLeftArea?.maxX, let right = screen.auxiliaryTopRightArea?.minX else { throw XCTSkip("This screen has no camera in its menu bar.") }
        let duck = try XCTUnwrap(flock.duck)
        for _ in 0..<200 {
            let x = screen.frame.minX + flock.offset(duck)
            XCTAssertFalse((left - 20...right + 20).contains(x), "\(x)")
            flock.walk()
        }
    }

    func testAnEdgeThatStaysDoesNotTremble() {
        let (small, large) = (NSRect(x: 1335, y: 80, width: 161, height: 34), NSRect(x: 1148, y: 80, width: 348, height: 365))
        for step in 0...40 {
            let frame = Motion.between(small, large, Double(step) / 40)
            XCTAssertEqual(frame.maxX, 1496)
            XCTAssertEqual(frame.minY, 80)
        }
        XCTAssertEqual(Motion.between(small, large, 0), small)
        XCTAssertEqual(Motion.between(small, large, 1.2), large)
    }

    func testADucklingLeavesWhenItsJobStarts() {
        let (flock, board) = flock(width: 348, waiting: 3)
        defer { flock.place = .nowhere; board.orderOut(nil) }
        XCTAssertEqual(flock.ducklings.count, 3)
        flock.count(running: 2, waiting: 2)
        XCTAssertEqual(flock.ducklings.count, 2)
        flock.count(running: 0, waiting: 0)
        XCTAssertEqual(flock.ducklings.count, 0)
    }

    func testEveryDrawingFitsItsGrid() {
        for bird in [Pose.Bird.duck, .duckling] {
            for pose in [Pose(bird: bird), Pose(bird: bird, feet: .tucked, hasWingsUp: true), Pose(bird: bird, beak: .open), Pose(bird: bird, isSitting: true), Pose(bird: bird, isCrouching: true)] {
                let bitmap = NSBitmapImageRep(cgImage: pose.image)
                for x in [0, bitmap.pixelsWide - 1] { for y in 0..<bitmap.pixelsHigh { XCTAssertEqual(bitmap.colorAt(x: x, y: y)?.alphaComponent, 0) } }
            }
        }
    }
}

@MainActor final class StillFlockTests: FlockTests {
    override var isStill: Bool { true }
}
