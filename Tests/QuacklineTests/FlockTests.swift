import AppKit
import XCTest
@testable import Quackline

@MainActor final class FlockTests: XCTestCase {
    func flock(width: CGFloat, waiting: Int) -> (Flock, NSPanel) {
        _ = NSApplication.shared
        let board = NSPanel(contentRect: NSRect(x: 100, y: 100, width: width, height: 34), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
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
                let all = [duck.x] + flock.ducklings.map(\.x)
                for x in all { XCTAssertTrue((26.9...width - 26.9).contains(x), "\(x) of \(width)") }
                for (one, next) in zip(all, all.dropFirst()) { XCTAssertGreaterThan(abs(one - next), 20, "they stand apart at \(width)") }
                // Behind the duck, not in front of it.
                if let first = flock.ducklings.first { XCTAssertEqual(first.x > duck.x, duck.isLeft) }
            }
        }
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
