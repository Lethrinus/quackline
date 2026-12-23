import AppKit
import SwiftUI

/// What the window shows. Hover and typing live here too, because `@State` would need all of
/// Xcode to build, and Homebrew builds with only the Command Line Tools.
@MainActor final class Model: ObservableObject {
    @Published var snapshot: Snapshot?
    @Published var now = Date()
    @Published var isLoading = false
    @Published var isMini = Model.kept("isMini", false) { didSet { keep(isMini, "isMini") } }
    @Published var isPinned = Model.kept("isPinned", true) { didSet { keep(isPinned, "isPinned") } }
    @Published var openLane: String?
    @Published var hovered: Work?
    @Published var hoveredButton: String?

    /// The repositories to watch; nil for the ones pushed to last.
    @Published var chosen = UserDefaults.standard.stringArray(forKey: "repos") {
        didSet { keep(chosen, "repos") }
    }
    @Published var isChoosing = false
    @Published var choices: [Choice] = []
    @Published var filter = ""
    @Published var filterNote: String?

    /// Drawn to a file: the person's settings stay as they are.
    let isShot: Bool
    let watcher: Watcher

    init(watcher: Watcher, isShot: Bool = false) { (self.watcher, self.isShot) = (watcher, isShot) }

    private func keep(_ value: Any?, _ key: String) {
        if !isShot { UserDefaults.standard.set(value, forKey: key) }
    }

    static func kept(_ key: String, _ usual: Bool) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? usual }

    static func live() -> Model {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("io.github.lethrinus.quackline")
        // Looks for the tool each time: it may be installed while Quackline runs.
        return Model(watcher: Watcher(file: folder.appendingPathComponent("state.json")) { await GitHub().get($0, etag: $1) })
    }

    var lanes: [Lane] { snapshot?.lanes.filter(\.isActive) ?? [] }
    var running: Int { lanes.reduce(0) { $0 + $1.running.count } }
    var waiting: Int { lanes.reduce(0) { $0 + $1.waiting.count } }

    var summary: String {
        guard let snapshot, snapshot.at > .distantPast else { return snapshot?.trouble == nil ? "Reading GitHub" : "Not connected" }
        if running + waiting == 0 { return "All quiet" }
        if waiting == 0 { return "\(running) running" }
        return running == 0 ? "\(waiting) waiting" : "\(running) running, \(waiting) waiting"
    }

    var ending: String? {
        guard let last = lanes.compactMap({ $0.clearsIn(now) }).max(by: { $0.minutes < $1.minutes }) else { return nil }
        let isLate = lanes.contains { $0.segments(now).contains { $0.kind == .late } }
        return "Done in \(isLate ? "at least" : "about") \(spell(last.minutes.rounded(.up)))"
    }

    /// Whatever moves things about in the window when it changes.
    struct Shape: Equatable {
        var isMini, isChoosing: Bool
        var openLane, trouble, filterNote, typed: String?
        var summary: String
        var at: Date?
    }

    var shape: Shape {
        Shape(isMini: isMini, isChoosing: isChoosing, openLane: openLane, trouble: snapshot?.trouble?.text, filterNote: filterNote, typed: typed, summary: summary, at: snapshot?.at)
    }

    func refresh(isPressed: Bool = false) {
        guard !isLoading else { return }
        isLoading = true
        Task {
            let snapshot = await watcher.refresh(chosen, isPressed: isPressed)
            isLoading = false
            now = Date()
            self.snapshot = snapshot
        }
    }

    // MARK: Choosing repositories

    func choose() {
        (isMini, isChoosing, filter, filterNote) = (false, true, "", nil)
        Task { choices = await watcher.choices() }
    }

    func finishChoosing() {
        isChoosing = false
        refresh()
    }

    /// The chosen first, so that they are found again, then the rest that fit what is typed.
    var listed: [String] {
        let chosen = chosen ?? []
        let all = chosen + choices.filter { !$0.isArchived }.map(\.name).filter { !chosen.contains($0) }
        return filter.isEmpty ? all : all.filter { $0.localizedCaseInsensitiveContains(filter) }
    }

    /// A repository typed in full that the list does not hold, such as someone else's public one.
    var typed: String? {
        let name = filter.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "https://github.com/", with: "")
        guard name.range(of: #"^[\w.-]+/[\w.-]+$"#, options: .regularExpression) != nil, !listed.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { return nil }
        return name
    }

    func toggle(_ repo: String) {
        var next = chosen ?? []
        if let at = next.firstIndex(of: repo) { next.remove(at: at) } else { next.append(repo) }
        chosen = next.isEmpty ? nil : next
    }

    func add(_ repo: String) {
        filterNote = "Looking for \(repo)"
        Task {
            guard let name = await watcher.find(repo) else { filterNote = "GitHub shows you no repository called \(repo)."; return }
            (filter, filterNote) = ("", nil)
            if chosen?.contains(name) != true { toggle(name) }
        }
    }
}
