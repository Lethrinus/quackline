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

        model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.changed() }.store(in: &watching)
        timers.append(.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } })
        watchScreen()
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

    func changed() {
        panel.level = model.isPinned ? .statusBar : .normal
        let line = NSMutableAttributedString()
        func add(_ symbol: String, _ text: String) {
            let mark = NSTextAttachment()
            mark.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
            line.append(NSAttributedString(attachment: mark))
            line.append(NSAttributedString(string: text, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)]))
        }
        if model.running > 0 { add("play.fill", " \(model.running)") }
        if model.waiting > 0 {
            if line.length > 0 { line.append(NSAttributedString(string: "  ")) }
            add("hourglass", " \(model.waiting)")
        }
        item.button?.image = line.length == 0 ? mark : nil
        item.button?.attributedTitle = line
        item.button?.toolTip = model.summary
        item.button?.setAccessibilityLabel("Quackline: \(model.summary)")
        flock.count(running: model.running, waiting: model.waiting)
        fit()
    }

    /// Follows the drawing's size; the corner nearest the screen's edge stays where it is.
    func fit(home: Bool = false) {
        guard let host = panel.contentView, let screen = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        host.layoutSubtreeIfNeeded()
        let size = host.intrinsicContentSize
        guard size.width > 0 else { return }
        let old = panel.frame
        var origin: NSPoint
        if home || old.width == 0 {
            let corner = home ? nil : UserDefaults.standard.array(forKey: "corner") as? [Double]
            let right = corner?.first ?? screen.maxX - 16
            origin = NSPoint(x: right - size.width, y: corner?.last ?? screen.minY + 16)
        } else {
            origin = NSPoint(x: old.midX > screen.midX ? old.maxX - size.width : old.minX, y: old.midY > screen.midY ? old.maxY - size.height : old.minY)
        }
        origin.x = min(max(origin.x, screen.minX), screen.maxX - size.width)
        origin.y = min(max(origin.y, screen.minY), screen.maxY - size.height)
        let frame = NSRect(origin: origin, size: size)
        if frame != old { panel.setFrame(frame, display: true); panel.invalidateShadow() }
        flock.follow()
    }

    func windowDidMove(_ note: Notification) { UserDefaults.standard.set([panel.frame.maxX, panel.frame.minY], forKey: "corner") }

    func show(_ isShown: Bool) {
        UserDefaults.standard.set(isShown, forKey: "isShown")
        guard isShown else { panel.orderOut(nil); if flock.place == .window { flock.settle() }; return }
        let wasShown = panel.isVisible
        model.now = Date()
        fit()
        panel.orderFrontRegardless()
        if !wasShown || flock.stage == nil { flock.settle() }
        if Date().timeIntervalSince(lastAsk) > 15 { lastAsk = .distantPast }
        tick()
    }

    @objc func pressed() {
        if NSApp.currentEvent?.type == .rightMouseUp { menu() } else { show(!panel.isVisible) }
    }

    func menu() {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, _ isOn: Bool = false) {
            let row = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            row.target = self
            row.state = isOn ? .on : .off
        }
        add(panel.isVisible ? "Hide Window" : "Show Window", #selector(toggleWindow))
        add("Keep on Top", #selector(togglePin), model.isPinned)
        add("Small Window", #selector(toggleMini), model.isMini)
        add("Move to the Bottom Right", #selector(goHome))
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

    @objc func toggleWindow() { show(!panel.isVisible) }
    @objc func togglePin() { model.isPinned.toggle() }
    @objc func toggleMini() { model.isMini.toggle(); show(true) }
    @objc func goHome() { show(true); fit(home: true) }
    // A second click sends it away.
    @objc func duckOnWindow() { flock.place = flock.place == .window ? .nowhere : .window; if flock.place == .window { show(true) } }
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
