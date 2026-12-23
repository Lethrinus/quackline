import AppKit

/// One bird on the stage. Core Animation moves it, so the app only wakes to choose what comes next.
@MainActor final class Bird {
    let layer = CALayer()
    let kind: Pose.Bird
    var isLeft = false
    private static var images: [Pose: CGImage] = [:]

    init(_ kind: Pose.Bird, dot: CGFloat) {
        self.kind = kind
        layer.anchorPoint = CGPoint(x: 0.5, y: 0)
        layer.magnificationFilter = .nearest
        layer.bounds = CGRect(origin: .zero, size: CGSize(width: Pose.grid.width * dot, height: Pose.grid.height * dot))
        rest()
    }

    var x: CGFloat { layer.position.x }

    func put(_ x: CGFloat) { quietly { layer.position = CGPoint(x: x, y: 0) } }
    func rest(isSitting: Bool = false) { quietly { layer.contents = image(Pose(isSitting: isSitting)) } }

    func walk(to goal: CGFloat, over time: TimeInterval, after delay: TimeInterval = 0) {
        isLeft = goal < x
        rest()
        let step = kind == .duck ? 0.36 : 0.24
        play([Pose(feet: .first), Pose(), Pose(feet: .second), Pose()], at: [0, 0.25, 0.5, 0.75], over: step, times: Float(time / step), after: delay)
        slide(to: goal, over: time, after: delay)
    }

    func hop(_ count: Int, height: CGFloat, to goal: CGFloat? = nil, after delay: TimeInterval = 0) {
        let one = 0.56
        if let goal, goal != x { isLeft = goal < x; rest() }
        play([Pose(isCrouching: true), Pose(feet: .tucked, hasWingsUp: true), Pose(isCrouching: true), Pose()], at: [0, 0.18, 0.82, 0.93], over: one, times: Float(count), after: delay)
        let jump = CAKeyframeAnimation(keyPath: "position.y")
        jump.values = [0, 0, height, 0, 0]
        jump.keyTimes = [0, 0.18, 0.5, 0.82, 1]
        jump.timingFunctions = [.init(name: .linear), .init(name: .easeOut), .init(name: .easeIn), .init(name: .linear)]
        jump.duration = one
        jump.repeatCount = Float(count)
        run(jump, "jump", after: delay)
        if let goal { slide(to: goal, over: one * Double(count), after: delay) }
    }

    func play(_ poses: [Pose], at times: [NSNumber], over time: TimeInterval, times count: Float = 1, after delay: TimeInterval = 0) {
        let film = CAKeyframeAnimation(keyPath: "contents")
        film.values = poses.map(image)
        film.keyTimes = times + [1]
        film.calculationMode = .discrete
        film.duration = time
        film.repeatCount = count
        run(film, "film", after: delay)
    }

    private func slide(to goal: CGFloat, over time: TimeInterval, after delay: TimeInterval) {
        let move = CABasicAnimation(keyPath: "position.x")
        move.fromValue = x
        move.toValue = goal
        move.duration = time
        move.fillMode = .backwards
        run(move, "move", after: delay)
        quietly { layer.position.x = goal }
    }

    /// Slow on purpose: dots this large gain nothing from 120 pictures a second.
    private func run(_ animation: CAAnimation, _ key: String, after delay: TimeInterval) {
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 30, preferred: 24)
        if delay > 0 { animation.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay }
        layer.add(animation, forKey: key)
    }

    private func image(_ pose: Pose) -> CGImage {
        var pose = pose
        (pose.bird, pose.isLeft) = (kind, isLeft)
        if let known = Bird.images[pose] { return known }
        let new = pose.image
        Bird.images[pose] = new
        return new
    }

    private func quietly(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}

/// The duck, with one duckling behind it for each waiting job. It sleeps while nothing runs.
@MainActor final class Flock {
    enum Place: String { case window, menuBar, nowhere }

    var place = Place(rawValue: UserDefaults.standard.string(forKey: "duck") ?? "") ?? .window {
        didSet { if isKept { UserDefaults.standard.set(place.rawValue, forKey: "duck") }; settle() }
    }
    /// Off in the tests, which leave the person's settings alone.
    var isKept = true
    var isAway = false { didSet { if isAway != oldValue { settle() } } }

    private(set) var stage: NSPanel?
    private(set) var duck: Bird?
    private(set) var ducklings: [Bird] = []
    private weak var board: NSPanel?
    private var running = 0
    private var waiting = 0
    private var coming: DispatchWorkItem?
    private var dot: CGFloat = 2
    private var isStill: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init(board: NSPanel) {
        self.board = board
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.settle() } }
    }

    static let edge: CGFloat = 27, gap: CGFloat = 10.5, lead: CGFloat = 14

    /// How many ducklings fit behind the duck, so that the line can still turn round.
    static func room(_ width: CGFloat, dot: CGFloat) -> Int {
        let free = (width - 2 * edge) * 0.62 - lead * dot
        return free < 0 ? 0 : Int(free / (gap * dot)) + 1
    }

    // MARK: Where it lives

    /// Builds the stage anew for the chosen place, or takes it away.
    func settle() {
        coming?.cancel()
        stage.map { $0.parent?.removeChildWindow($0); $0.orderOut(nil) }
        (stage, duck, ducklings) = (nil, nil, [])
        guard !isAway, place != .nowhere, place == .menuBar || board?.isVisible == true else { return }
        let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        let view = Pond { [weak self] in self?.poked() }
        view.wantsLayer = true
        window.contentView = view
        if place == .menuBar {
            // Clicks belong to the menus beneath. Without fullScreenAuxiliary it stays off full-screen apps.
            window.ignoresMouseEvents = true
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            window.level = .init(NSWindow.Level.statusBar.rawValue + 1)
        } else {
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        }
        stage = window
        dot = 2
        follow()
        if place == .menuBar { dot = window.frame.height > 28 ? 1.5 : 1 }
        let bird = Bird(.duck, dot: dot)
        view.layer?.addSublayer(bird.layer)
        bird.put(place == .menuBar ? track.upperBound * 0.45 : track.upperBound)
        duck = bird
        gather()
        if place == .menuBar { window.orderFrontRegardless() } else { board?.addChildWindow(window, ordered: .above) }
        next(after: 0.6)
    }

    /// Keeps the stage on the board's upper edge, or on the menu bar.
    func follow() {
        guard let stage else { return }
        if place == .menuBar {
            guard let screen = NSScreen.screens.first else { return }
            let height = max(screen.frame.maxY - screen.visibleFrame.maxY, 24)
            stage.setFrame(NSRect(x: screen.frame.minX, y: screen.frame.maxY - height + 2, width: screen.frame.width, height: height - 2), display: true)
        } else if let board {
            stage.level = board.level
            let frame = NSRect(x: board.frame.minX, y: board.frame.maxY - 1, width: board.frame.width, height: 68)
            guard frame != stage.frame else { return }
            stage.setFrame(frame, display: true)
            gather()
            for bird in [duck].compactMap({ $0 }) + ducklings where !track.contains(bird.x) {
                bird.layer.removeAllAnimations()
                bird.put(min(max(bird.x, track.lowerBound), track.upperBound))
            }
        }
    }

    /// From one round corner to the other.
    private var track: ClosedRange<CGFloat> {
        Flock.edge...max((stage?.frame.width ?? 200) - Flock.edge, Flock.edge + 1)
    }

    /// Between one duckling and the next, and between the duck and the first.
    private var gap: CGFloat { Flock.gap * dot }
    private var lead: CGFloat { Flock.lead * dot }
    private var tail: CGFloat { ducklings.isEmpty ? 0 : lead + gap * CGFloat(ducklings.count - 1) }

    // MARK: Who is there

    func count(running: Int, waiting: Int) {
        let hasStarted = running > self.running
        let isDone = running + waiting == 0 && self.running > 0
        (self.running, self.waiting) = (running, waiting)
        guard stage != nil else { return }
        gather()
        if (hasStarted || isDone) && !isStill { next(after: cheer()) }
    }

    /// As many ducklings as jobs that wait and the edge has room for.
    private func gather() {
        guard let stage, let view = stage.contentView, let duck else { return }
        let wanted = min(waiting, Flock.room(stage.frame.width, dot: dot), 12)
        while ducklings.count > wanted { ducklings.removeLast().layer.removeFromSuperlayer() }
        while ducklings.count < wanted {
            let small = Bird(.duckling, dot: dot)
            small.isLeft = duck.isLeft
            small.rest()
            ducklings.append(small)
            let behind = duck.x + (duck.isLeft ? tail : -tail)
            small.put(min(max(behind, track.lowerBound), track.upperBound))
            view.layer?.insertSublayer(small.layer, at: 0)
        }
    }

    // MARK: What they do

    private func next(after delay: TimeInterval) {
        coming?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.act() } }
        coming = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func act() {
        guard stage != nil else { return }
        if isStill { return next(after: blink()) }
        if running + waiting == 0, Int.random(in: 0..<10) < 6 { return next(after: sleep()) }
        switch Int.random(in: 0..<20) {
        case 0..<9: next(after: walk())
        case 9..<13: next(after: hop(Int.random(in: 1...3), isMoving: true))
        case 13..<16: next(after: quack())
        default: next(after: blink())
        }
    }

    func poked() { next(after: isStill ? blink() : cheer()) }

    @discardableResult func blink() -> TimeInterval {
        for bird in everyone {
            bird.play([Pose(), Pose(isBlinking: true), Pose()], at: [0, 0.5, 0.55], over: 2.4, after: bird.kind == .duck ? 0 : .random(in: 0...1))
        }
        return 2.6
    }

    @discardableResult func sleep() -> TimeInterval {
        let time = 9.0
        duck?.play([Pose(isBlinking: true, isSitting: true), Pose(isBlinking: true), Pose()], at: [0, 0.93, 0.97], over: time)
        return time
    }

    @discardableResult func quack() -> TimeInterval {
        duck?.play([Pose(beak: .open), Pose()], at: [0, 0.55], over: 0.4, times: 3)
        // The ducklings answer.
        for (at, small) in ducklings.enumerated() { small.play([Pose(beak: .open), Pose()], at: [0, 0.5], over: 0.3, times: 2, after: 1.2 + Double(at) * 0.12) }
        return 2.4 + Double(ducklings.count) * 0.12
    }

    @discardableResult func cheer() -> TimeInterval {
        guard let duck else { return 1 }
        duck.hop(3, height: high)
        for (at, small) in ducklings.enumerated() { small.hop(3, height: high * 0.6, after: 0.12 * Double(at + 1)) }
        return 2 + 0.12 * Double(ducklings.count)
    }

    @discardableResult func walk(to goal: CGFloat? = nil) -> TimeInterval {
        guard let duck else { return 1 }
        let reach: CGFloat = place == .menuBar ? 340 : 170
        let goal = place(goal ?? duck.x + .random(in: -reach...reach))
        let time = max(Double(abs(goal - duck.x)) / 32, 0.3)
        duck.walk(to: goal, over: time)
        var longest = time
        for (at, small) in ducklings.enumerated() {
            let spot = goal + (duck.isLeft ? 1 : -1) * (lead + gap * CGFloat(at))
            // They set off a little later, and run when the line turns round.
            let (delay, own) = (0.14 * Double(at + 1), max(time, Double(abs(spot - small.x)) / 60))
            if abs(spot - small.x) > 1 { small.walk(to: spot, over: own, after: delay) }
            longest = max(longest, delay + own)
        }
        face(after: longest)
        return longest + .random(in: 0.3...1.4)
    }

    @discardableResult func hop(_ count: Int, isMoving: Bool) -> TimeInterval {
        guard let duck else { return 1 }
        let way: CGFloat = duck.x > (track.lowerBound + track.upperBound) / 2 ? -1 : 1
        // With a line behind it, it only hops where it stands.
        duck.hop(count, height: high, to: isMoving && ducklings.isEmpty ? place(duck.x + way * 20 * CGFloat(count)) : nil)
        return 0.56 * Double(count) + .random(in: 0.3...1.4)
    }

    private var everyone: [Bird] { [duck].compactMap { $0 } + ducklings }
    private var high: CGFloat { place == .menuBar ? 6 : 22 }

    /// The nearest spot to `goal` that leaves room for the line behind the duck.
    private func place(_ goal: CGFloat) -> CGFloat {
        guard let duck else { return goal }
        var goal = goal
        // Turns round at the end of the track instead of stopping there.
        if !track.contains(goal) { goal = duck.x - (goal - duck.x) }
        func room(_ isLeft: Bool) -> ClosedRange<CGFloat> {
            isLeft ? track.lowerBound...max(track.upperBound - tail, track.lowerBound) : min(track.lowerBound + tail, track.upperBound)...track.upperBound
        }
        let isLeft = goal < duck.x
        goal = min(max(goal, room(isLeft).lowerBound), room(isLeft).upperBound)
        // Already at that end: off to the other one.
        if abs(goal - duck.x) < 1 || (goal < duck.x) != isLeft { goal = isLeft ? track.upperBound : track.lowerBound }
        return goal
    }

    /// After the walk the ducklings look where the duck looks.
    private func face(after time: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + time) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let duck = self.duck else { return }
                for small in self.ducklings where small.isLeft != duck.isLeft && small.layer.animation(forKey: "move") == nil {
                    small.isLeft = duck.isLeft
                    small.rest()
                }
            }
        }
    }
}

/// Only the birds take a click: macOS lets clicks through where a window is clear.
final class Pond: NSView {
    let poked: () -> Void
    init(_ poked: @escaping () -> Void) { self.poked = poked; super.init(frame: .zero) }
    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { poked() }
}
