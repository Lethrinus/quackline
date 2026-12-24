import AppKit

/// One of the displays that are connected.
struct Display: Equatable {
    /// Stays the same when the display is unplugged and comes back.
    var id: String
    /// All of it, and what the menu bar and the Dock leave.
    var frame, room: NSRect

    /// The one with the menu bar comes first.
    @MainActor static var all: [Display] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
            let id = CGDisplayCreateUUIDFromDisplayID(number).flatMap { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String? }
            return Display(id: id ?? "\(number)", frame: screen.frame, room: screen.visibleFrame)
        }
    }

    /// The one that holds most of a window, or the nearest when none does.
    static func under(_ window: NSRect, of all: [Display]) -> Display? {
        func shared(_ display: Display) -> CGFloat { let part = display.frame.intersection(window); return part.width * part.height }
        func away(_ display: Display) -> CGFloat {
            let (x, y) = (window.midX, window.midY)
            return hypot(x - min(max(x, display.frame.minX), display.frame.maxX), y - min(max(y, display.frame.minY), display.frame.maxY))
        }
        if let most = all.max(by: { shared($0) < shared($1) }), shared(most) > 0 { return most }
        return all.min { away($0) < away($1) }
    }

    /// The window, moved as little as it takes to see all of it.
    func hold(_ window: NSRect) -> NSRect {
        var held = window
        held.origin.x = max(min(window.minX, room.maxX - window.width), room.minX)
        held.origin.y = max(min(window.minY, room.maxY - window.height), room.minY)
        return held
    }

    /// The same place on another display: a corner stays that corner, the middle the middle.
    func carry(_ window: NSRect, to other: Display) -> NSRect {
        func along(_ at: CGFloat, _ from: CGFloat, _ free: CGFloat, _ to: CGFloat, _ room: CGFloat) -> CGFloat {
            (to + (free > 0 ? min(max((at - from) / free, 0), 1) : 0) * max(room, 0)).rounded()
        }
        return other.hold(NSRect(
            x: along(window.minX, room.minX, room.width - window.width, other.room.minX, other.room.width - window.width),
            y: along(window.minY, room.minY, room.height - window.height, other.room.minY, other.room.height - window.height),
            width: window.width, height: window.height
        ))
    }
}

/// Where the person left the window: on which display, and how far its lower right corner is from
/// that display's own.
struct Spot: Equatable {
    var display: String
    var right, bottom: CGFloat

    init(_ window: NSRect, on display: Display) {
        (self.display, right, bottom) = (display.id, display.frame.maxX - window.maxX, window.minY - display.frame.minY)
    }

    /// As it is kept in the settings.
    var kept: [Any] { [display, Double(right), Double(bottom)] }
    init?(_ kept: [Any]?) {
        guard let kept, kept.count == 3, let display = kept[0] as? String, let right = kept[1] as? Double, let bottom = kept[2] as? Double, right.isFinite, bottom.isFinite else { return nil }
        (self.display, self.right, self.bottom) = (display, right, bottom)
    }

    /// Nil while that display is not connected.
    func frame(_ size: NSSize, of all: [Display]) -> NSRect? {
        guard let display = all.first(where: { $0.id == display }) else { return nil }
        return display.hold(NSRect(x: display.frame.maxX - right - size.width, y: display.frame.minY + bottom, width: size.width, height: size.height))
    }
}
