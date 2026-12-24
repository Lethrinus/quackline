import AppKit
import XCTest
@testable import Quackline

/// A laptop with a larger monitor above it, a little to the left, as on many desks.
final class SpotTests: XCTestCase {
    let laptop = Display(id: "laptop", frame: NSRect(x: 0, y: 0, width: 1512, height: 982), room: NSRect(x: 0, y: 64, width: 1512, height: 885))
    let monitor = Display(id: "monitor", frame: NSRect(x: -183, y: 982, width: 1920, height: 1080), room: NSRect(x: -183, y: 982, width: 1920, height: 1080))
    let small = NSSize(width: 161, height: 34)

    func testAWindowIsOnTheDisplayThatHoldsMostOfIt() {
        let all = [laptop, monitor]
        XCTAssertEqual(Display.under(NSRect(x: 1335, y: 80, width: 161, height: 34), of: all), laptop)
        XCTAssertEqual(Display.under(NSRect(x: 1560, y: 998, width: 161, height: 34), of: all), monitor)
        XCTAssertEqual(Display.under(NSRect(x: 600, y: 960, width: 161, height: 34), of: all), laptop, "22 of 34 points are below")
        // Its display was unplugged: the nearest one that is left.
        XCTAssertEqual(Display.under(NSRect(x: 1560, y: 998, width: 161, height: 34), of: [laptop]), laptop)
        XCTAssertNil(Display.under(NSRect(x: 0, y: 0, width: 161, height: 34), of: []))
    }

    func testItComesBackWhereItWasLeft() throws {
        let left = NSRect(x: 1560, y: 998, width: 161, height: 34)
        let spot = try XCTUnwrap(Spot(Spot(left, on: monitor).kept))
        XCTAssertEqual(spot.frame(small, of: [laptop, monitor]), left)
        // A larger window keeps its lower right corner there.
        let large = try XCTUnwrap(spot.frame(NSSize(width: 348, height: 365), of: [laptop, monitor]))
        XCTAssertEqual(large.maxX, left.maxX)
        XCTAssertEqual(large.minY, left.minY)
        XCTAssertNil(spot.frame(small, of: [laptop]), "that display is not there")
    }

    func testItFollowsItsDisplayWhenThatMoves() throws {
        let spot = Spot(NSRect(x: 1560, y: 998, width: 161, height: 34), on: monitor)
        var moved = monitor
        moved.frame.origin = NSPoint(x: 1512, y: 0)
        moved.room = moved.frame
        XCTAssertEqual(spot.frame(small, of: [laptop, moved]), NSRect(x: 1560 + 183 + 1512, y: 16, width: 161, height: 34))
        // Fewer points than before: still all of it to be seen.
        moved.frame.size = NSSize(width: 1280, height: 720)
        moved.room = moved.frame
        for x in [-183.0, 300, 1576] {
            let frame = try XCTUnwrap(Spot(NSRect(x: x, y: 2028, width: 161, height: 34), on: monitor).frame(small, of: [moved]))
            XCTAssertTrue(moved.room.contains(frame), "\(frame)")
        }
    }

    func testWhatIsKeptIsReadWithCare() {
        for kept in [nil, [], ["laptop"], ["laptop", 1], ["laptop", "a", 2], [1, 2, 3], ["laptop", Double.nan, 1]] as [[Any]?] { XCTAssertNil(Spot(kept)) }
    }

    func testCarriedToTheOtherDisplayAndBack() {
        for (x, y) in [(0.0, 64.0), (1351, 64), (0, 915), (1351, 915), (1335, 80), (700, 500)] {
            let here = NSRect(origin: NSPoint(x: x, y: y), size: small)
            let there = laptop.carry(here, to: monitor), back = monitor.carry(there, to: laptop)
            XCTAssertTrue(monitor.room.contains(there), "\(there)")
            XCTAssertEqual(back.minX, here.minX, accuracy: 1)
            XCTAssertEqual(back.minY, here.minY, accuracy: 1)
        }
        // A corner stays that corner.
        XCTAssertEqual(laptop.carry(NSRect(x: 1351, y: 64, width: 161, height: 34), to: monitor).maxX, monitor.room.maxX)
        // As large as the display, or larger: its lower left corner.
        XCTAssertEqual(laptop.carry(NSRect(x: 0, y: 64, width: 1512, height: 885), to: laptop).origin, laptop.room.origin)
    }
}
