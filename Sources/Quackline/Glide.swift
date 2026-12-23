import AppKit
import SwiftUI

/// How the window and what is in it move: together, on one curve.
enum Motion {
    static let time = 0.34
    private static let curve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.2, y: 0.8), endControlPoint: UnitPoint(x: 0.2, y: 1))
    static let move = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: time)
    static let brief = Animation.easeOut(duration: 0.14)
    /// The person asked for less motion in System Settings.
    @MainActor static var isStill: Bool { pretended ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// For the tests, which try both.
    @MainActor static var pretended: Bool?

    /// The frame when `part` of the time is over, in whole points, as macOS rounds a window to them.
    /// Each edge is rounded by itself, so that one that stays does not tremble.
    static func between(_ from: NSRect, _ to: NSRect, _ part: Double) -> NSRect {
        let done = part >= 1 ? 1 : curve.value(at: max(part, 0))
        func edge(_ one: CGFloat, _ other: CGFloat) -> CGFloat { done == 1 ? other : (one + (other - one) * done).rounded() }
        let (left, low) = (edge(from.minX, to.minX), edge(from.minY, to.minY))
        return NSRect(x: left, y: low, width: edge(from.maxX, to.maxX) - left, height: edge(from.maxY, to.maxY) - low)
    }
}

/// Takes the window to a new frame, one picture of the display at a time. AppKit's own way
/// would leave the duck behind.
@MainActor final class Glide: NSObject {
    private(set) var goal: NSRect?
    private var link: CADisplayLink?
    private var from = NSRect.zero
    /// Counted from the first picture: laying out the large window takes a moment.
    private var began: Double?
    private let step: (NSRect) -> Void

    init(_ step: @escaping (NSRect) -> Void) { self.step = step }

    func go(from: NSRect, to: NSRect, on view: NSView) {
        link?.invalidate()
        (self.from, goal, began) = (from, to, nil)
        link = view.displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    /// Leaves the window where it is.
    func stop() {
        link?.invalidate()
        (link, goal) = (nil, nil)
    }

    /// Straight to the end, if it is not there yet.
    func finish() {
        guard let goal else { return stop() }
        stop()
        step(goal)
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let goal else { return finish() }
        began = began ?? link.timestamp
        let part = (link.targetTimestamp - (began ?? 0)) / Motion.time
        if part >= 1 { finish() } else { step(Motion.between(from, goal, part)) }
    }
}
