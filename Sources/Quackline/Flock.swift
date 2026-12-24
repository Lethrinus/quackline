import AppKit

/// One bird on the stage. Core Animation moves it, so the app only wakes to choose what comes next.
@MainActor final class Bird {
    let layer = CALayer()
    let kind: Pose.Bird
    let dot: CGFloat
    var isLeft = false
    private static var images: [Pose: CGImage] = [:]

    init(_ kind: Pose.Bird, dot: CGFloat) {
        (self.kind, self.dot) = (kind, dot)
        layer.anchorPoint = CGPoint(x: 0.5, y: 0)
        layer.magnificationFilter = .nearest
        layer.bounds = CGRect(origin: .zero, size: CGSize(width: Pose.grid.width * dot, height: Pose.grid.height * dot))
        rest()
    }

    var x: CGFloat { layer.position.x }
    /// Where it is on its way there.
    var seen: CGPoint {
        let isMoving = ["move", "jump"].contains { layer.animation(forKey: $0) != nil }
        return isMoving ? layer.presentation()?.position ?? layer.position : layer.position
    }

    func put(_ x: CGFloat, _ y: CGFloat = 0) { quietly { layer.position = CGPoint(x: x, y: y) } }
    func rest(isSitting: Bool = false) { quietly { layer.contents = image(Pose(isSitting: isSitting)) } }

    func walk(to goal: CGFloat, over time: TimeInterval, after delay: TimeInterval = 0) {
        isLeft = goal < x
        rest()
        let step = kind == .duck ? 0.36 : 0.24
        play([Pose(feet: .first), Pose(), Pose(feet: .second), Pose()], at: [0, 0.25, 0.5, 0.75], over: step, times: Float(time / step), after: delay)
        slide("position.x", to: goal, over: time, after: delay)
    }

    func hop(_ count: Int, height: CGFloat, to goal: CGFloat? = nil, isTurning: Bool = true, after delay: TimeInterval = 0) {
        let one = 0.56
        if let goal, goal != x, isTurning { isLeft = goal < x; rest() }
        play([Pose(isCrouching: true), Pose(feet: .tucked, hasWingsUp: true), Pose(isCrouching: true), Pose()], at: [0, 0.18, 0.82, 0.93], over: one, times: Float(count), after: delay)
        let jump = CAKeyframeAnimation(keyPath: "position.y")
        jump.values = [0, 0, height, 0, 0]
        jump.keyTimes = [0, 0.18, 0.5, 0.82, 1]
        jump.timingFunctions = [.init(name: .linear), .init(name: .easeOut), .init(name: .easeIn), .init(name: .linear)]
        jump.duration = one
        jump.repeatCount = Float(count)
        run(jump, "jump", after: delay, rate: 60)
        if let goal { slide("position.x", to: goal, over: one * Double(count), after: delay) }
    }

    /// Breaks off its walk where it is now.
    func halt() {
        guard layer.animation(forKey: "move") != nil else { return }
        let at = seen.x
        layer.removeAnimation(forKey: "move")
        quietly { layer.position.x = at }
    }

    /// Stops for a click and quacks. In the air it flutters down first.
    func hold() {
        let at = seen
        layer.removeAllAnimations()
        put(at.x, at.y)
        rest()
        if at.y > 1 { flap(over: 0.3); slide("position.y", to: 0, over: 0.3, key: "jump") } else { play([Pose(beak: .open), Pose()], at: [0, 0.7], over: 0.3) }
    }

    /// Ducks down, then goes on its wings along an arc to `goal`, where it is `scale` times as large.
    func fly(to goal: CGPoint, scale: CGFloat, over time: TimeInterval, after delay: TimeInterval) {
        let (from, start) = (layer.position, delay + Bird.crouch)
        let (dx, dy) = (goal.x - from.x, goal.y - from.y)
        isLeft = dx < 0
        rest()
        play([Pose(isCrouching: true)], at: [0], over: Bird.crouch, after: delay, key: "crouch")
        flap(over: time, after: start)
        let arc = CGMutablePath()
        arc.move(to: from)
        // Steeply up and then level, or level and then down.
        if dy > 0 {
            arc.addCurve(to: goal, control1: CGPoint(x: from.x + dx * 0.05, y: from.y + dy * 0.6), control2: CGPoint(x: from.x + dx * 0.4, y: goal.y))
        } else {
            arc.addCurve(to: goal, control1: CGPoint(x: from.x + dx * 0.6, y: from.y), control2: CGPoint(x: goal.x, y: goal.y - dy * 0.4))
        }
        let move = CAKeyframeAnimation(keyPath: "position")
        move.path = arc
        move.calculationMode = .paced
        let size = CABasicAnimation(keyPath: "transform.scale")
        (size.fromValue, size.toValue) = (1, scale)
        for (animation, key) in [(move, "move"), (size, "size")] as [(CAPropertyAnimation, String)] {
            animation.duration = time
            animation.timingFunction = .init(controlPoints: 0.45, 0, 0.3, 1)
            animation.fillMode = .backwards
            run(animation, key, after: start, rate: 60)
        }
        put(goal.x, goal.y)
        quietly { layer.transform = CATransform3DMakeScale(scale, scale, 1) }
    }
    static let crouch = 0.14

    private func flap(over time: TimeInterval, after delay: TimeInterval = 0) {
        play([Pose(feet: .tucked, hasWingsUp: true), Pose(feet: .tucked)], at: [0, 0.5], over: 0.2, times: Float(time / 0.2), after: delay)
    }

    func fade(isIn: Bool, over time: TimeInterval = 0.3, after delay: TimeInterval = 0) {
        let fade = CABasicAnimation(keyPath: "opacity")
        (fade.fromValue, fade.toValue) = (isIn ? 0 : 1, isIn ? 1 : 0)
        fade.duration = time
        fade.fillMode = .backwards
        run(fade, "fade", after: delay)
        quietly { layer.opacity = isIn ? 1 : 0 }
    }

    func play(_ poses: [Pose], at times: [NSNumber], over time: TimeInterval, times count: Float = 1, after delay: TimeInterval = 0, key: String = "film") {
        let film = CAKeyframeAnimation(keyPath: "contents")
        film.values = poses.map(image)
        film.keyTimes = times + [1]
        film.calculationMode = .discrete
        film.duration = time
        film.repeatCount = count
        run(film, key, after: delay)
    }

    private func slide(_ path: String, to goal: CGFloat, over time: TimeInterval, after delay: TimeInterval = 0, key: String = "move") {
        let move = CABasicAnimation(keyPath: path)
        move.fromValue = path == "position.x" ? seen.x : seen.y
        move.toValue = goal
        move.duration = time
        move.fillMode = .backwards
        run(move, key, after: delay)
        quietly { layer.setValue(goal, forKeyPath: path) }
    }

    /// Slow on purpose: a walk gains nothing from 120 pictures a second. 30 goes evenly into 60 and 120.
    private func run(_ animation: CAAnimation, _ key: String, after delay: TimeInterval, rate: Float = 30) {
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: rate, preferred: rate)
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
}

/// Without the short fade that Core Animation adds to every change of a layer.
@MainActor private func quietly(_ change: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    change()
    CATransaction.commit()
}

/// The duck, with one duckling behind it for each waiting job. It sleeps while nothing runs.
@MainActor final class Flock {
    enum Place: String { case window, menuBar, nowhere }

    var place = Place(rawValue: UserDefaults.standard.string(forKey: "duck") ?? "") ?? .window {
        didSet {
            if isKept { UserDefaults.standard.set(place.rawValue, forKey: "duck") }
            if !fly(from: oldValue) { settle() }
        }
    }
    /// Off in the tests, which leave the person's settings alone.
    var isKept = true
    var isAway = false { didSet { if isAway != oldValue { settle() } } }
    /// Two clicks send it to the other place.
    var sent: () -> Void = {}

    /// The duck's window. The ducklings share it, except over the menu bar: there they have their
    /// own, which lets every click through, so that only the duck itself can stand in the way.
    private(set) var stage: NSPanel?
    private(set) var nest: NSPanel?
    /// In the air between the two places.
    private(set) var sky: NSPanel?
    private(set) var duck: Bird?
    private(set) var ducklings: [Bird] = []
    private weak var board: NSPanel?
    private var running = 0
    private var waiting = 0
    private var coming: DispatchWorkItem?
    private var dot: CGFloat = 2
    private var isStill: Bool { Motion.isStill }

    /// What the birds stand on. When the window grows to the left it slides the other way inside the
    /// stage, so that they keep their place on the screen.
    private var grounds: [CALayer] = []
    private var shift: CGFloat = 0
    /// How far the stage reaches past the window on each side, for a bird that hops back onto it.
    private var margin: CGFloat { place == .window ? 200 : 0 }
    /// Where they may stand, on the ground: from one round corner to the other.
    private(set) var track: ClosedRange<CGFloat> = 0...1

    init(board: NSPanel) {
        self.board = board
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.settle() } }
        // A window that is moved while it is hidden: a moment after it shows, macOS takes the duck's
        // along once more. Not while the person drags it, when both are on their way together.
        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: nil, queue: nil) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let moved = note.object as? NSWindow, moved === self.stage, self.place == .window, NSEvent.pressedMouseButtons == 0 else { return }
                self.follow()
            }
        }
    }

    static let edge: CGFloat = 27, gap: CGFloat = 10.5, lead: CGFloat = 14

    /// How many ducklings fit behind the duck, so that the line can still turn round.
    static func room(_ width: CGFloat, dot: CGFloat) -> Int {
        let free = (width - 2 * edge) * 0.62 - lead * dot
        return free < 0 ? 0 : Int(free / (gap * dot)) + 1
    }

    /// How far a bird stands from the left end of the window or the menu bar.
    func offset(_ bird: Bird) -> CGFloat { bird.x + shift }

    // MARK: Where it lives

    private func panel(_ view: NSView) -> NSPanel {
        let window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        view.wantsLayer = true
        window.contentView = view
        // Without fullScreenAuxiliary it stays off full-screen apps.
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.level = .init(NSWindow.Level.statusBar.rawValue + 1)
        return window
    }

    /// The strip along the top of the screen, and how large a bird's dots are there.
    private func menuBar() -> (frame: NSRect, dot: CGFloat)? {
        guard let screen = NSScreen.screens.first else { return nil }
        let height = max(screen.frame.maxY - screen.visibleFrame.maxY, 24) - 2
        return (NSRect(x: screen.frame.minX, y: screen.frame.maxY - height, width: screen.frame.width, height: height), height > 28 ? 1.5 : 1)
    }

    /// The part of the menu bar behind the camera, where nobody can see or click the duck.
    private var camera: ClosedRange<CGFloat>? {
        guard place == .menuBar, let screen = NSScreen.screens.first, let left = screen.auxiliaryTopLeftArea?.maxX, let right = screen.auxiliaryTopRightArea?.minX, left < right else { return nil }
        return left - 25...right + 25
    }
    /// The same spot, or one beside the camera: on its left or on its right.
    private func seen(_ x: CGFloat, onLeft: Bool) -> CGFloat {
        guard let camera, camera.contains(x) else { return x }
        return onLeft ? camera.lowerBound : camera.upperBound
    }

    /// Where on the screen the duck comes down, and how many already follow it.
    private struct Landing { var x: CGFloat, isLeft: Bool, line: Int }

    /// Builds the stage anew for the chosen place, or takes it away.
    func settle(isUnseen: Bool = false) { settle(nil, isUnseen: isUnseen) }
    private func settle(_ landing: Landing?, isUnseen: Bool = false) {
        coming?.cancel()
        for old in [stage, nest, sky].compactMap({ $0 }) {
            old.parent?.removeChildWindow(old)
            // The new stage needs a moment to be drawn.
            if landing == nil { old.orderOut(nil) } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { old.orderOut(nil) } }
        }
        (stage, nest, sky, duck, ducklings, shift) = (nil, nil, nil, nil, [], 0)
        guard !isAway, place != .nowhere, place == .menuBar || board?.isVisible == true else { return }
        // Never set ignoresMouseEvents to false: that would catch the clicks on the clear parts too.
        let view = Pond { [weak self] in self?.clicked($0) }
        let window = panel(view)
        if isUnseen { window.alphaValue = 0 }
        stage = window
        dot = place == .menuBar ? menuBar()?.dot ?? 1 : 2
        grounds = [CALayer(), CALayer()]
        if place == .menuBar {
            let other = panel(NSView())
            other.ignoresMouseEvents = true
            other.contentView?.layer?.addSublayer(grounds[0])
            nest = other
        } else {
            window.collectionBehavior.insert(.fullScreenAuxiliary)
            view.layer?.addSublayer(grounds[0])
        }
        view.layer?.addSublayer(grounds[1])
        follow()
        fence(width: window.frame.width - 2 * margin)
        let bird = Bird(.duck, dot: dot)
        bird.isLeft = landing?.isLeft ?? false
        bird.rest()
        quietly { grounds[1].addSublayer(bird.layer) }
        bird.put(landing.map { min(max($0.x - window.frame.minX - margin, track.lowerBound), track.upperBound) } ?? (place == .menuBar ? seen(window.frame.minX + track.upperBound * 0.45, onLeft: true) - window.frame.minX : track.upperBound))
        duck = bird
        gather(known: landing?.line ?? .max)
        if place == .menuBar { nest?.orderFrontRegardless(); window.orderFrontRegardless() } else { board?.addChildWindow(window, ordered: .above) }
        if landing != nil { bird.play([Pose(isCrouching: true)], at: [0], over: 0.16) }
        next(after: landing == nil ? 0.6 : 1)
    }

    /// Keeps the stage on the board's upper edge, or on the menu bar. `moved` is how far the board's
    /// left edge went while its right one stayed: the birds on it keep their place on the screen.
    func follow(moved: CGFloat = 0) {
        guard let stage else { return }
        // The window's size is no business of a duck in the menu bar.
        if place == .window { shift -= moved }
        quietly { for ground in grounds { ground.position.x = margin + shift } }
        if place == .menuBar {
            guard let frame = menuBar()?.frame, frame != stage.frame else { return }
            for window in [stage, nest] { window?.setFrame(frame, display: true) }
        } else if let board {
            stage.level = board.level
            let frame = NSRect(x: board.frame.minX - margin, y: board.frame.maxY - 1, width: board.frame.width + 2 * margin, height: 68)
            if frame != stage.frame { stage.setFrame(frame, display: true) }
        }
    }

    /// The board is about to be this wide. Whoever would stand beside it hops back, still in line.
    func make(room width: CGFloat, moved: CGFloat = 0) {
        guard place == .window, stage != nil else { return }
        fence(width: width, moved: moved)
        gather()
        guard let duck, everyone.contains(where: { !track.contains($0.x) }) else { return lineUp() }
        let goal = near(duck.x)
        if isStill { return lineUp() }
        duck.hop(1, height: 12, to: goal, isTurning: false)
        for (at, small) in ducklings.enumerated() { small.hop(1, height: 8, to: spot(at, behind: goal), isTurning: false, after: 0.04 * Double(at + 1)) }
        next(after: 1.2)
    }

    /// The duck goes ahead when there is no room behind it for the whole line.
    private func lineUp() {
        guard let duck else { return }
        let isCrowded = ducklings.last.map { abs($0.x - spot(ducklings.count - 1, behind: duck.x)) > 1 } ?? false
        guard isCrowded || everyone.contains(where: { !track.contains($0.x) }) else { return }
        let goal = near(duck.x)
        if isStill { stand(at: goal, isLeft: duck.isLeft) } else if abs(goal - duck.x) > 1 { next(after: walk(to: goal)) }
    }

    /// There at once, without a walk.
    private func stand(at goal: CGFloat, isLeft: Bool) {
        guard let duck else { return }
        for bird in everyone { bird.isLeft = isLeft; bird.rest() }
        duck.put(goal)
        for (at, small) in ducklings.enumerated() { small.put(spot(at, behind: goal)) }
    }

    /// The spot nearest to `x` that leaves room for the line, the way the duck looks now.
    private func near(_ x: CGFloat) -> CGFloat {
        let free = room(isLeft: duck?.isLeft == true)
        return min(max(x, free.lowerBound), free.upperBound)
    }

    private func fence(width: CGFloat, moved: CGFloat = 0) {
        let left = Flock.edge - (shift - moved)
        track = left...max(left + width - 2 * Flock.edge, left + 1)
    }

    /// Between one duckling and the next, and between the duck and the first.
    private var gap: CGFloat { Flock.gap * dot }
    private var lead: CGFloat { Flock.lead * dot }
    private var tail: CGFloat { ducklings.isEmpty ? 0 : lead + gap * CGFloat(ducklings.count - 1) }
    private func spot(_ at: Int, behind goal: CGFloat) -> CGFloat { goal + (duck?.isLeft == true ? 1 : -1) * (lead + gap * CGFloat(at)) }

    // MARK: From one place to the other

    /// The whole line, on its wings. False when there is nothing to see of it.
    private func fly(from old: Place) -> Bool {
        guard !isAway, !isStill, old != place, old != .nowhere, place != .nowhere, let stage, duck != nil,
              let board, board.isVisible, NSScreen.screens.first?.frame.contains(NSPoint(x: board.frame.midX, y: board.frame.midY)) == true else { return false }
        let from = everyone.map { CGPoint(x: stage.frame.minX + (grounds.last?.position.x ?? 0) + $0.seen.x, y: stage.frame.minY + $0.seen.y) }
        let looks = everyone.map(\.isLeft)
        for window in [stage, nest] { window?.ignoresMouseEvents = true }
        return launch(from: from, looks: looks, dot: dot)
    }

    /// `from` holds the duck's spot on the screen and then the ducklings', `looks` whether each looks left.
    private func launch(from: [CGPoint], looks: [Bool], dot: CGFloat) -> Bool {
        guard let board, let bar = menuBar() else { return false }
        coming?.cancel()
        // Towards the middle of the menu bar, or to the far end of the window.
        let (ground, size) = place == .menuBar ? (bar.frame, bar.dot) : (NSRect(x: board.frame.minX, y: board.frame.maxY - 1, width: board.frame.width, height: 68), 2)
        let line = min(from.count - 1, Flock.room(ground.width, dot: size))
        let tail = line == 0 ? 0 : (Flock.lead + Flock.gap * CGFloat(line - 1)) * size
        let isLeft = from[0].x > ground.midX
        var goal = place == .menuBar ? from[0].x + (isLeft ? -150 : 150) : isLeft ? ground.minX : ground.maxX
        goal = seen(goal, onLeft: !isLeft)
        let (low, high) = (ground.minX + Flock.edge + (isLeft ? 0 : tail), ground.maxX - Flock.edge - (isLeft ? tail : 0))
        goal = min(max(goal, low), max(low, high))
        let to = from.indices.map { at in
            CGPoint(x: at == 0 ? goal : goal + (isLeft ? 1 : -1) * (Flock.lead + Flock.gap * CGFloat(min(at, max(line, 1)) - 1)) * size, y: ground.minY)
        }

        let all = from + to
        let (minX, maxX, minY, maxY) = (all.map(\.x).min()! - 60, all.map(\.x).max()! + 60, all.map(\.y).min()! - 10, all.map(\.y).max()! + 60)
        let air = panel(NSView())
        air.ignoresMouseEvents = true
        air.collectionBehavior.insert(.fullScreenAuxiliary)
        air.setFrame(NSRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY), display: false)
        let time = min(max(hypot(goal - from[0].x, to[0].y - from[0].y) / 700, 0.7), 1.3)
        for at in from.indices.reversed() {
            let bird = Bird(at == 0 ? .duck : .duckling, dot: dot)
            bird.isLeft = looks[at]
            bird.put(from[at].x - minX, from[at].y - minY)
            air.contentView?.layer?.addSublayer(bird.layer)
            let delay = 0.09 * Double(at)
            bird.fly(to: CGPoint(x: to[at].x - minX, y: to[at].y - minY), scale: size / dot, over: time, after: delay)
            // No room for it over there.
            if at > line { bird.fade(isIn: false, after: delay + time * 0.6) }
        }
        air.orderFrontRegardless()
        for old in [stage, nest, sky].compactMap({ $0 }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { old.parent?.removeChildWindow(old); old.orderOut(nil) }
        }
        (stage, nest, sky, duck, ducklings) = (nil, nil, air, nil, [])
        // Until the last one is down, or gone.
        later(max(Bird.crouch + time + 0.09 * Double(line) + 0.02, from.count - 1 > line ? time * 0.6 + 0.09 * Double(from.count - 1) + 0.3 : 0)) {
            // The window may have grown or gone elsewhere meanwhile: on they fly, to where its edge is now.
            if $0.place == .window, $0.board?.isVisible == true, let edge = $0.board?.frame, abs(edge.maxY - 1 - ground.minY) > 4 || !(edge.minX...edge.maxX).contains(goal),
               $0.launch(from: Array(to.prefix(line + 1)), looks: Array(repeating: isLeft, count: line + 1), dot: size) { return }
            $0.settle(Landing(x: goal, isLeft: isLeft, line: line))
        }
        return true
    }

    // MARK: Who is there

    func count(running: Int, waiting: Int) {
        let hasStarted = running > self.running
        let isDone = running + waiting == 0 && self.running > 0
        (self.running, self.waiting) = (running, waiting)
        guard stage != nil else { return }
        let line = ducklings.count
        gather()
        if (hasStarted || isDone) && !isStill { next(after: cheer()) } else if ducklings.count > line { lineUp() }
    }

    /// As many ducklings as jobs that wait and the edge has room for. Those past `known` fade in.
    private func gather(known: Int? = nil) {
        guard stage != nil, let duck else { return }
        let wanted = min(waiting, Flock.room(track.upperBound - track.lowerBound + 2 * Flock.edge, dot: dot), 12)
        while ducklings.count > wanted {
            let gone = ducklings.removeLast()
            if isStill { quietly { gone.layer.removeFromSuperlayer() }; continue }
            gone.hop(1, height: high * 0.5)
            gone.fade(isIn: false, after: 0.15)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { quietly { gone.layer.removeFromSuperlayer() } }
        }
        while ducklings.count < wanted {
            let small = Bird(.duckling, dot: dot)
            small.isLeft = duck.isLeft
            small.rest()
            ducklings.append(small)
            small.put(min(max(spot(ducklings.count - 1, behind: duck.x), track.lowerBound), track.upperBound))
            quietly { grounds[0].insertSublayer(small.layer, at: 0) }
            if ducklings.count > known ?? 0, !isStill { small.fade(isIn: true) }
        }
    }

    // MARK: What they do

    private func next(after delay: TimeInterval) { later(delay) { $0.act() } }

    private func later(_ delay: TimeInterval, _ then: @escaping @MainActor (Flock) -> Void) {
        coming?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { if let self { then(self) } } }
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

    /// One click: it stops and quacks, and hops once no second click can follow. Two: off it goes.
    func clicked(_ count: Int) {
        guard let duck, stage != nil else { return }
        if count == 2 { return sent() }
        guard count == 1 else { return }
        if !isStill { for bird in everyone { bird.hold() } }
        // The second click may land beside it, so for that moment it is wider than it looks.
        let pad = CALayer()
        pad.backgroundColor = CGColor(gray: 0.5, alpha: 0.02)
        pad.frame = duck.layer.bounds.insetBy(dx: -4 * dot, dy: 0)
        quietly { duck.layer.addSublayer(pad) }
        DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval) { quietly { pad.removeFromSuperlayer() } }
        later(NSEvent.doubleClickInterval) {
            // Over the menu bar it steps aside: the click may have been for what is under it.
            let aside = $0.place(duck.x + (duck.isLeft ? -90 : 90))
            if $0.isStill {
                if $0.place == .menuBar { $0.stand(at: aside, isLeft: aside < duck.x) }
                return $0.next(after: $0.blink())
            }
            $0.next(after: $0.place == .menuBar ? $0.walk(to: aside, pace: 110) : $0.cheer())
        }
    }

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

    @discardableResult func walk(to goal: CGFloat? = nil, pace: Double = 32) -> TimeInterval {
        guard let duck else { return 1 }
        for bird in everyone { bird.halt() }
        let reach: CGFloat = place == .menuBar ? 340 : 170
        let goal = place(goal ?? duck.x + .random(in: -reach...reach))
        let time = max(Double(abs(goal - duck.x)) / pace, 0.3)
        duck.walk(to: goal, over: time)
        var longest = time
        for (at, small) in ducklings.enumerated() {
            let spot = spot(at, behind: goal)
            // They set off a little later, and run when the line turns round.
            let (delay, own) = (0.14 * Double(at + 1), max(time, Double(abs(spot - small.x)) / max(60, pace)))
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
        let isLeft = goal < duck.x
        let free = room(isLeft: isLeft)
        goal = min(max(goal, free.lowerBound), free.upperBound)
        // It walks past the camera, but does not stop there.
        if let left = stage?.frame.minX { goal = seen(left + goal, onLeft: isLeft) - left }
        // Already at that end: off to the other one.
        if abs(goal - duck.x) < 1 || (goal < duck.x) != isLeft { goal = isLeft ? track.upperBound : track.lowerBound }
        return goal
    }

    private func room(isLeft: Bool) -> ClosedRange<CGFloat> {
        isLeft ? track.lowerBound...max(track.upperBound - tail, track.lowerBound) : min(track.lowerBound + tail, track.upperBound)...track.upperBound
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
    let clicked: (Int) -> Void
    init(_ clicked: @escaping (Int) -> Void) { self.clicked = clicked; super.init(frame: .zero) }
    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { clicked(event.clickCount) }
}
