import AppKit
import Combine
import ServiceManagement
import SwiftUI

/// Takes the first click: the window never makes Quackline the active app.
final class Host<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Without a title bar a window takes no typing unless it says so; the search field needs it.
final class BoardPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = Model.live()
    var item: NSStatusItem!
    var panel: NSPanel!
    var flock: Flock!
    var glide: Glide!
    /// The window grows to the left, so the duck must not go along with its left edge.
    var isRightFixed = false
    /// Where the person left the window. macOS moves it when its display goes, and that does not count.
    var spot = Spot(UserDefaults.standard.array(forKey: "spot")) { didSet { UserDefaults.standard.set(spot?.kept, forKey: "spot") } }
    /// Where the window was last seen, to tell the person's moves from the app's own.
    var seen = NSRect.zero
    var displays = Display.all
    /// Displays come or go: what moves now is macOS's doing.
    var isRearranging = false
    var settling: DispatchWorkItem?
    /// What the person asked for; the window is still visible while it fades out.
    var isShown = false
    var timers: [Timer] = []
    var watching = Set<AnyCancellable>()
    var isAway = false
    var lastAsk = Date.distantPast
    let mark = Pose.mark(1)

    func applicationDidFinishLaunching(_ note: Notification) {
        let twins = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        if twins.count > 1 { NSApp.terminate(nil); return }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "quackline"
        item.button?.target = self
        item.button?.action = #selector(pressed)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        let host = Host(rootView: Board(model: model) { [weak self] in self?.show(false) })
        host.sizingOptions = [.intrinsicContentSize]
        panel = BoardPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovableByWindowBackground = true
        panel.acceptsMouseMovedEvents = true
        panel.allowsToolTipsWhenApplicationIsInactive = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.delegate = self
        flock = Flock(board: panel)
        flock.sent = { [weak self] in self?.sendDuck() }
        glide = Glide { [weak self] in self?.place($0) }

        model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.changed() }.store(in: &watching)
        timers.append(.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } })
        watchScreen()
        watchDisplays()
        changed()
        if Model.kept("isShown", true) { show(true) } else { flock.settle(); tick() }
    }

    /// Every 30 seconds while the window shows jobs, every minute otherwise, never with the screen off.
    func tick() {
        guard !isAway else { return }
        if panel.isVisible { model.now = Date() }
        let every: TimeInterval = panel.isVisible && model.running + model.waiting > 0 ? 30 : 60
        guard Date().timeIntervalSince(lastAsk) >= every else { return }
        lastAsk = Date()
        model.refresh()
    }

    func watchScreen() {
        func away(_ value: Bool) -> @Sendable (Notification) -> Void { { [weak self] _ in MainActor.assumeIsolated { self?.isAway = value; self?.flock.isAway = value } } }
        let power = NSWorkspace.shared.notificationCenter
        power.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main, using: away(true))
        power.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main, using: away(false))
        let lock = DistributedNotificationCenter.default()
        lock.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main, using: away(true))
        lock.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main, using: away(false))
    }

    /// macOS says so before it moves the windows of a display that goes, and again when all is done.
    func watchDisplays() {
        CGDisplayRegisterReconfigurationCallback({ _, _, app in
            guard let app else { return }
            let me = Unmanaged<App>.fromOpaque(app).takeUnretainedValue()
            if Thread.isMainThread { MainActor.assumeIsolated { me.rearrange() } } else { DispatchQueue.main.async { me.rearrange() } }
        }, Unmanaged.passUnretained(self).toOpaque())
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self, Display.all != self.displays { self.rearrange() } }
        }
    }

    /// Waits until the displays have come to rest, then puts the window back where the person left it.
    func rearrange() {
        isRearranging = true
        settling?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.settle() } }
        settling = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    func settle() {
        (isRearranging, displays, seen) = (false, Display.all, panel.frame)
        let size = (glide.goal ?? panel.frame).size
        guard size.width > 0 else { return }
        if let back = spot?.frame(size, of: displays), back != panel.frame { put(back) } else { fit() }
    }

    func changed() {
        panel.level = model.isPinned ? .statusBar : .normal
        drawItem()
        flock.count(running: model.running, waiting: model.waiting)
        fit()
    }

    /// The numbers stand in the menu bar only while the window does not show them. Room is short there:
    /// when it runs out, macOS draws the items of other apps on top of each other.
    static func counts(running: Int, waiting: Int, isShown: Bool, isPinned: Bool) -> [(symbol: String, count: Int)] {
        // Not kept on top, the window may be behind others.
        isShown && isPinned ? [] : [("play.fill", running), ("hourglass", waiting)].filter { $0.1 > 0 }
    }

    func drawItem() {
        let line = NSMutableAttributedString()
        func add(_ symbol: String, _ text: String) {
            let mark = NSTextAttachment()
            mark.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
            line.append(NSAttributedString(attachment: mark))
            line.append(NSAttributedString(string: text, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)]))
        }
        for (symbol, count) in App.counts(running: model.running, waiting: model.waiting, isShown: isShown, isPinned: model.isPinned) {
            if line.length > 0 { line.append(NSAttributedString(string: "  ")) }
            add(symbol, " \(count)")
        }
        item.button?.image = line.length == 0 ? mark : nil
        item.button?.attributedTitle = line
        item.button?.toolTip = model.summary
        item.button?.setAccessibilityLabel("Quackline: \(model.summary)")
    }

    /// Follows the drawing's size, smoothly; the corner nearest the screen's edge stays where it is.
    func fit(home: Bool = false) {
        let all = Display.all, old = glide.goal ?? panel.frame
        guard let host = panel.contentView, let first = all.first else { return }
        host.layoutSubtreeIfNeeded()
        let ideal = host.intrinsicContentSize
        guard ideal.width > 0 else { return }
        // Whole points, as macOS rounds a window to them.
        let size = NSSize(width: ideal.width.rounded(.up), height: ideal.height.rounded(.up))
        let isNew = old.width == 0, display = isNew ? first : Display.under(old, of: all) ?? first, room = display.room
        var frame = NSRect(origin: NSPoint(x: room.maxX - 16 - size.width, y: room.minY + 16), size: size)
        if home {
            spot = Spot(frame, on: display)
        } else if isNew {
            frame = (spot == nil ? earlier(size) : spot?.frame(size, of: all)) ?? frame
        } else {
            frame.origin = NSPoint(x: old.midX > room.midX ? old.maxX - size.width : old.minX, y: old.midY > room.midY ? old.maxY - size.height : old.minY)
        }
        frame = (isNew ? Display.under(frame, of: all) ?? display : display).hold(frame)
        guard frame != old else { return flock.follow() }
        isRightFixed = abs(frame.maxX - panel.frame.maxX) < 0.5
        flock.make(room: size.width, moved: isRightFixed ? frame.minX - panel.frame.minX : 0)
        // Not while the person may be dragging it: the two would pull against each other.
        if isShown, panel.isVisible, !Motion.isStill, NSEvent.pressedMouseButtons == 0 { glide.go(from: panel.frame, to: frame, on: host) } else { glide.stop(); place(frame) }
    }

    /// The corner that Quackline 0.2.1 and earlier kept, counted from the main display.
    func earlier(_ size: NSSize) -> NSRect? {
        guard let corner = UserDefaults.standard.array(forKey: "corner") as? [Double], corner.count == 2 else { return nil }
        return NSRect(x: corner[0] - size.width, y: corner[1], width: size.width, height: size.height)
    }

    /// One step of the way there.
    func place(_ frame: NSRect) {
        let old = panel.frame
        seen = frame
        panel.setFrame(frame, display: true)
        seen = panel.frame
        panel.invalidateShadow()
        flock.follow(moved: isRightFixed ? panel.frame.minX - old.minX : 0)
        if glide.goal == nil { flock.make(room: frame.width); keep() }
    }

    /// At once to another place, which may be on another display: gone here, and fading in there.
    func put(_ frame: NSRect) {
        glide.stop()
        isRightFixed = false
        if isShown { panel.alphaValue = 0 }
        place(frame)
        if isShown { appear() }
        fit()
    }

    func windowDidMove(_ note: Notification) {
        guard glide.goal == nil, !isRearranging, panel.frame != seen else { return }
        seen = panel.frame
        keep(isChosen: true)
    }

    /// Only the person chooses another display. Until then the window may stand on this one for as
    /// long as its own is not connected.
    func keep(isChosen: Bool = false) {
        guard let display = Display.under(panel.frame, of: Display.all), isChosen || spot == nil || spot?.display == display.id else { return }
        spot = Spot(panel.frame, on: display)
    }

    func show(_ isShown: Bool) {
        UserDefaults.standard.set(isShown, forKey: "isShown")
        (self.isShown, model.now) = (isShown, Date())
        drawItem()
        guard isShown else {
            fade(to: 0) { [weak self] in
                guard let self, !self.isShown else { return }
                glide.finish()
                panel.orderOut(nil)
                if flock.place == .window { flock.settle() }
            }
            return
        }
        let wasShown = panel.isVisible
        fit()
        if !wasShown { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        if wasShown {
            if flock.sky == nil, flock.stage == nil { flock.settle() }
            fade(to: 1)
        } else { appear() }
        if Date().timeIntervalSince(lastAsk) > 15 { lastAsk = .distantPast }
        tick()
    }

    /// The window fades in where it was not before. For the first tenth of a second macOS may have the
    /// duck's window somewhere else, so the duck follows when that is over.
    func appear() {
        let isOnIt = flock.place == .window
        if flock.sky == nil, flock.stage == nil || isOnIt { flock.settle(isUnseen: isOnIt) }
        let stage = isOnIt ? flock.stage : nil
        fade(to: 1, [panel])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            if let self, isShown, let stage, stage === flock.stage { fade(to: 1, [stage]) }
        }
    }

    /// The window and the duck on it, or only one of them.
    func fade(to alpha: CGFloat, _ only: [NSWindow]? = nil, then: @escaping @MainActor () -> Void = {}) {
        let windows = only ?? [panel, flock.place == .window ? flock.stage : nil].compactMap { $0 }
        guard !Motion.isStill else { windows.forEach { $0.alphaValue = alpha }; return then() }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            windows.forEach { $0.animator().alphaValue = alpha }
        } completionHandler: { MainActor.assumeIsolated { then() } }
    }

    @objc func pressed() {
        if NSApp.currentEvent?.type == .rightMouseUp { menu() } else { show(!isShown) }
    }

    /// Two clicks on the duck: up to the menu bar, or back down to the window.
    func sendDuck() {
        if flock.place == .window { flock.place = .menuBar } else { show(true); flock.place = .window }
    }

    func menu() {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, _ isOn: Bool = false) {
            let row = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            row.target = self
            row.state = isOn ? .on : .off
        }
        add(isShown ? "Hide Window" : "Show Window", #selector(toggleWindow))
        add("Keep on Top", #selector(togglePin), model.isPinned)
        add("Small Window", #selector(toggleMini), model.isMini)
        add("Move to the Bottom Right", #selector(goHome))
        if NSScreen.screens.count > 1 { add(NSScreen.screens.count == 2 ? "Move to the Other Display" : "Move to the Next Display", #selector(goAcross)) }
        menu.addItem(.separator())
        add("Duck on the Window", #selector(duckOnWindow), flock.place == .window)
        add("Duck in the Menu Bar", #selector(duckOnMenuBar), flock.place == .menuBar)
        menu.addItem(.separator())
        add("Choose Repositories…", #selector(choose))
        add("Refresh Now", #selector(refreshNow))
        add("Open at Login", #selector(toggleLogin), SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        add("Quit Quackline", #selector(quit))
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    @objc func toggleWindow() { show(!isShown) }
    @objc func togglePin() { model.isPinned.toggle() }
    @objc func toggleMini() { model.isMini.toggle(); show(true) }
    @objc func goHome() { show(true); fit(home: true) }
    @objc func goAcross() {
        let all = Display.all
        guard let here = Display.under(glide.goal ?? panel.frame, of: all), let at = all.firstIndex(of: here), all.count > 1 else { return }
        put(here.carry(glide.goal ?? panel.frame, to: all[(at + 1) % all.count]))
        keep(isChosen: true)
        if !isShown { show(true) }
    }
    // A second click sends it away.
    @objc func duckOnWindow() { if flock.place == .window { flock.place = .nowhere } else { show(true); flock.place = .window } }
    @objc func duckOnMenuBar() { flock.place = flock.place == .menuBar ? .nowhere : .menuBar }
    @objc func choose() { model.choose(); show(true) }
    @objc func refreshNow() { model.refresh(isPressed: true) }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Quackline could not change whether it opens at login."
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}
