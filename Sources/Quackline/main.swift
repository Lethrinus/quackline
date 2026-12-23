import AppKit
import ServiceManagement

let args = CommandLine.arguments
func value(_ name: String) -> String? { args.firstIndex(of: name).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } }

/// Runs a command that waits for answers, then ends. The app itself must not start from inside
/// such a wait: its timers would never fire.
func finish(_ work: @escaping @MainActor () async throws -> Void) -> Never {
    Task { @MainActor in
        do { try await work(); exit(0) } catch { FileHandle.standardError.write(Data("\(error)\n".utf8)); exit(1) }
    }
    // Not dispatchMain(), which would leave the main thread, and drawing needs it.
    while true { RunLoop.main.run(mode: .default, before: .distantFuture) }
}

if args.contains("--list") {
    // `--list`: what the window would show, as text.
    finish {
        let model = Model.live()
        let snapshot = await model.watcher.refresh(model.chosen)
        if let trouble = snapshot.trouble { print(trouble.text); trouble.remedy.map { print("Run: \($0)") } }
        for lane in snapshot.lanes {
            print("\(lane.id): \(lane.isActive ? "\(lane.running.count) running, \(lane.waiting.count) waiting" : lane.isOffline ? "runner offline" : "quiet")")
            for work in lane.running { print("  ▶ \(work.title), \(spell(work.minutes(Date())))") }
            for work in lane.waiting { print("  … \(work.title), \(work.blocker ?? "waiting \(spell(work.minutes(Date())))")") }
        }
    }
} else if let out = value("--poses") {
    try drawPoses(to: out)
} else if let out = value("--icon") {
    try drawIcon(to: out)
} else if args.contains("--shot") {
    _ = NSApplication.shared
    finish { try await shoot(args) }
} else if let to = value("--login") {
    // `--login on|off`: the same switch as the menu's, for a script.
    finish {
        if to == "on" { try SMAppService.mainApp.register() } else { try await SMAppService.mainApp.unregister() }
        print(SMAppService.mainApp.status == .enabled ? "opens at login" : "does not open at login")
    }
} else {
    let delegate = MainActor.assumeIsolated { App() }
    let app = NSApplication.shared
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
