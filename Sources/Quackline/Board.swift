import AppKit
import SwiftUI

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { look in
            let hex = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
    static let work = Color(light: 0x257DE0, dark: 0x338CED)
    static let late = Color(light: 0xC2521F, dark: 0xF18A59)
    static let good = Color(light: 0x008A17, dark: 0x0AAC23)
    static let bad = Color(light: 0xDC3C3D, dark: 0xEB6263)
}

/// The minutes every strip shares, so that lanes can be read against each other.
struct Scale {
    let past, future: Double
    init(_ lanes: [Lane], _ now: Date) {
        let all = lanes.flatMap { $0.segments(now) }
        past = min(max(all.map { -$0.start }.max() ?? 0, 3), 10)
        future = min(max(all.map(\.end).max() ?? 0, 8), 60) * 1.04
    }
    func x(_ minute: Double, _ width: Double) -> Double { (min(max(minute, -past), future) + past) / (past + future) * width }
    var step: Double { [2, 5, 10, 15, 20].first { future / $0 <= 4 } ?? 20 }
}

struct Strip: View {
    let segments: [Segment]
    let scale: Scale
    @ObservedObject var model: Model
    static let row = 13.0

    var rows: Int { (segments.map(\.row).max() ?? 0) + 1 }

    var body: some View {
        GeometryReader { box in
            let width = box.size.width
            ZStack(alignment: .topLeading) {
                ForEach(0..<rows, id: \.self) { row in
                    Capsule().fill(.primary.opacity(0.05)).frame(height: 10).offset(y: 3 + Double(row) * Strip.row)
                }
                ForEach(segments) { segment in
                    let from = scale.x(segment.start, width)
                    let to = scale.x(segment.end, width)
                    bar(segment, width: max(to - from - 2, 4), done: scale.x(0, width) - from)
                        .contentShape(Rectangle())
                        .onHover { model.hovered = $0 ? segment.work : (model.hovered?.id == segment.work.id ? nil : model.hovered) }
                        .onTapGesture { open(segment.work.url) }
                        .accessibilityLabel(segment.work.title)
                        .accessibilityAddTraits(.isLink)
                        .offset(x: from + 1, y: 3 + Double(segment.row) * Strip.row)
                }
                RoundedRectangle(cornerRadius: 1).fill(.primary).frame(width: 2, height: Double(rows) * Strip.row + 3).offset(x: scale.x(0, width) - 1)
                    .allowsHitTesting(false)
            }
        }
        .frame(height: Double(rows) * Strip.row + 3)
    }

    @ViewBuilder func bar(_ segment: Segment, width: Double, done: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: 3)
        let dash = StrokeStyle(lineWidth: 1, dash: segment.isGuess ? [3, 2] : [])
        switch segment.kind {
        case .running, .late:
            let color = segment.kind == .late ? Color.late : .work
            ZStack(alignment: .leading) {
                shape.fill(color.opacity(0.32))
                Rectangle().fill(color).frame(width: min(max(done, 0), width))
            }
            .frame(width: width, height: 10).clipShape(shape)
        case .queued:
            shape.fill(.primary.opacity(0.17)).overlay(shape.strokeBorder(.primary.opacity(0.28), style: dash)).frame(width: width, height: 10)
        case .blocked:
            shape.fill(.clear).overlay(shape.strokeBorder(Color.late, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))).frame(width: width, height: 10)
        }
    }
}

struct Axis: View {
    let scale: Scale
    var body: some View {
        GeometryReader { box in
            let width = box.size.width
            ZStack(alignment: .topLeading) {
                mark("now", at: scale.x(0, width), .primary)
                ForEach(Array(stride(from: scale.step, through: scale.future * 0.94, by: scale.step)), id: \.self) { minute in
                    mark("\(Int(minute)) min", at: scale.x(minute, width), .secondary)
                }
            }
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
    func mark(_ text: String, at x: Double, _ style: HierarchicalShapeStyle) -> some View {
        Text(text).font(.system(size: 10)).monospacedDigit().foregroundStyle(style).fixedSize().frame(width: 0).offset(x: x)
    }
}

struct LaneView: View {
    let lane: Lane
    let scale: Scale
    @ObservedObject var model: Model

    var now: Date { model.now }
    var isOpen: Bool { model.openLane == lane.id }
    var hovered: Work? { model.hovered.flatMap { over in (lane.running + lane.waiting).contains { $0.id == over.id } ? over : nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Button { model.openLane = isOpen ? nil : lane.id } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(lane.name).font(.system(size: 12, weight: .semibold)).layoutPriority(1)
                    Text(note).font(.system(size: 11)).foregroundStyle(noteStyle).truncationMode(.tail)
                        .contentTransition(.opacity).animation(model.isShot ? nil : Motion.brief, value: hovered?.id)
                    Spacer(minLength: 4)
                    if let left = lane.clearsIn(now) {
                        Text("\(left.isAtLeast ? "at least " : "")\(spell(left.minutes.rounded(.up)))").font(.system(size: 12, weight: .medium)).monospacedDigit().contentTransition(.numericText()).layoutPriority(1)
                    }
                }
                .lineLimit(1).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Lists the jobs")
            Strip(segments: lane.segments(now), scale: scale, model: model)
            if isOpen {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(lane.running) { row($0, isRunning: true) }
                    ForEach(lane.waiting) { row($0, isRunning: false) }
                }
                .padding(.vertical, 3)
                .transition(.opacity)
            }
        }
    }

    var noteStyle: AnyShapeStyle { hovered == nil && lane.running.isEmpty && lane.waiting.contains { $0.blocker != nil } ? AnyShapeStyle(Color.late) : AnyShapeStyle(.secondary) }

    /// What the pointer is on, else the running job.
    var note: String {
        if let hovered { return "\(hovered.title), \(state(hovered, isRunning: lane.running.contains { $0.id == hovered.id }))" }
        if let work = lane.running.first {
            let name = work.job.isEmpty ? work.workflow : work.job
            if lane.segments(now).contains(where: { $0.kind == .late }) { return "\(name), longer than usual" }
            return lane.running.count > 1 ? "\(name) and \(lane.running.count - 1) more" : name
        }
        return lane.waiting.compactMap(\.blocker).first ?? "about to start"
    }

    func state(_ work: Work, isRunning: Bool) -> String {
        if isRunning { return "\(spell(work.minutes(now)))\(work.usual.map { " of about \(spell(max($0, 1)))" } ?? "")" }
        return work.blocker ?? "waiting \(spell(work.minutes(now)))"
    }

    func row(_ work: Work, isRunning: Bool) -> some View {
        Button { open(work.url) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: isRunning ? "play.fill" : work.blocker == nil ? "hourglass" : "exclamationmark.triangle.fill")
                    .font(.system(size: 9)).foregroundStyle(isRunning ? AnyShapeStyle(Color.work) : work.blocker == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.late)).frame(width: 12)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(work.title).truncationMode(.middle)
                        Spacer(minLength: 4)
                        Text(state(work, isRunning: isRunning)).monospacedDigit().foregroundStyle(.secondary).layoutPriority(1)
                    }
                    Text([work.step, work.branch].filter { !$0.isEmpty }.joined(separator: ", ")).font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 11)).lineLimit(1).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct IconButton: View {
    let symbol, label: String
    @ObservedObject var model: Model
    let action: () -> Void
    var body: some View {
        let isOver = model.hoveredButton == symbol
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(isOver ? .primary : .secondary)
                .frame(width: 22, height: 22).background(.primary.opacity(isOver ? 0.1 : 0), in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain).onHover { model.hoveredButton = $0 ? symbol : model.hoveredButton == symbol ? nil : model.hoveredButton }.help(label).accessibilityLabel(label)
        .animation(Motion.brief, value: isOver)
    }
}

struct Board: View {
    @ObservedObject var model: Model
    let hide: () -> Void
    static let width = 348.0

    var body: some View {
        // Each at its own size, whatever the window has on its way there. The first line of the small
        // window and of the large one lie in the same corner, so one turns into the other.
        ZStack(alignment: .topLeading) {
            if model.isMini { mini.transition(.opacity) } else if model.isChoosing { Chooser(model: model).fixedSize().transition(.opacity) } else { full.fixedSize().transition(.opacity) }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .background { if model.isShot { Color(nsColor: .windowBackgroundColor) } else { Glass() } }
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(.primary.opacity(0.12)))
        .animation(model.isShot || Motion.isStill ? nil : Motion.move, value: model.shape)
    }

    var radius: Double { model.isMini ? 17 : 16 }

    var mini: some View {
        Button { (model.hoveredButton, model.isMini) = (nil, false) } label: {
            HStack(spacing: 8) {
                Circle().fill(model.running > 0 ? Color.work : .secondary.opacity(0.5)).frame(width: 7, height: 7)
                    .background { if model.running > 0, !model.isShot { Ripple().allowsHitTesting(false) } }
                Text(model.summary).font(.system(size: 12, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
            }
            .fixedSize().padding(.horizontal, 14).frame(height: 34)
            .background(.primary.opacity(model.hoveredButton == "small" ? 0.07 : 0)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityHint("Opens the large window")
        .onHover { model.hoveredButton = $0 ? "small" : nil }
        .animation(Motion.brief, value: model.hoveredButton)
    }

    var full: some View {
        let lanes = model.lanes
        let scale = Scale(lanes, model.now)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.summary).font(.system(size: 15, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
                    if let ending = model.ending { Text(ending).font(.system(size: 11)).monospacedDigit().contentTransition(.numericText()).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 8)
                IconButton(symbol: "checklist", label: "Choose repositories", model: model) { model.choose() }
                IconButton(symbol: model.isPinned ? "pin.fill" : "pin", label: model.isPinned ? "Stop keeping on top" : "Keep on top", model: model) { model.isPinned.toggle() }
                IconButton(symbol: "arrow.clockwise", label: "Refresh now", model: model) { model.refresh(isPressed: true) }
                IconButton(symbol: "minus", label: "Make small", model: model) { model.isMini = true }
                IconButton(symbol: "xmark", label: "Hide to the menu bar", model: model, action: hide)
            }
            .padding(.trailing, -6)

            if !lanes.isEmpty {
                let list = VStack(alignment: .leading, spacing: 9) { ForEach(lanes) { LaneView(lane: $0, scale: scale, model: model) } }
                VStack(spacing: 5) {
                    if lanes.count > 9 { ScrollView(showsIndicators: false) { list }.frame(height: 380) } else { list }
                    Axis(scale: scale)
                }
            }

            if let finished = model.snapshot?.finished, !finished.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Just finished").font(.system(size: 11, weight: .semibold))
                    ForEach(finished, content: row)
                }
            }

            if let remedy = model.snapshot?.trouble?.remedy {
                Text(model.snapshot?.trouble?.text ?? "").font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Run this in Terminal:").font(.system(size: 11)).foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Text(remedy).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                        Spacer(minLength: 4)
                        IconButton(symbol: "doc.on.doc", label: "Copy the command", model: model) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(remedy, forType: .string)
                        }
                    }
                    .padding(.leading, 10).padding(.trailing, 4).padding(.vertical, 4)
                    .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                }
            } else if let warning {
                Text(warning).font(.system(size: 11)).foregroundStyle(Color.late).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(width: Board.width)
    }

    func row(_ one: Finished) -> some View {
        let (symbol, style, word): (String, AnyShapeStyle, String) = switch one.conclusion {
        case "success": ("checkmark", AnyShapeStyle(Color.good), "Succeeded")
        case "cancelled": ("minus", AnyShapeStyle(.secondary), "Cancelled")
        default: ("xmark", AnyShapeStyle(Color.bad), "Failed")
        }
        return Button { open(one.url) } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 9, weight: .bold)).frame(width: 12).foregroundStyle(style).accessibilityLabel(word)
                Text("\(one.repo), \(one.workflow)").truncationMode(.tail)
                Spacer(minLength: 4)
                Text("\(spell(max(0, model.now.timeIntervalSince(one.endedAt)) / 60)) ago").monospacedDigit().foregroundStyle(.secondary).layoutPriority(1)
            }
            .font(.system(size: 11)).lineLimit(1).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var warning: String? {
        guard let snapshot = model.snapshot else { return nil }
        if let trouble = snapshot.trouble { return "The last refresh failed: \(trouble.text)" }
        if snapshot.isSaving { return "Few GitHub requests are left this hour. Goes on in \(spell(max(0, snapshot.resetAt.timeIntervalSince(model.now)) / 60))." }
        let closed = snapshot.lanes.filter(\.isOffline).map(\.name)
        if !closed.isEmpty { return "Runner offline: \(closed.joined(separator: ", "))" }
        let old = model.now.timeIntervalSince(snapshot.at) / 60
        return old > 5 ? "This is from \(spell(old)) ago" : nil
    }
}

/// Which repositories to watch.
struct Chooser: View {
    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Repositories").font(.system(size: 15, weight: .semibold))
                    Text(model.chosen.map { "Watching \($0.count)" } ?? "Watching the \(Watcher.recent) you can see that were pushed to last")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { model.finishChoosing() }.controlSize(.small).keyboardShortcut(.defaultAction)
            }
            TextField("Search, or type owner/name", text: $model.filter).textFieldStyle(.roundedBorder).font(.system(size: 12))
            if let typed = model.typed {
                Button { model.add(typed) } label: { Label("Watch \(typed)", systemImage: "plus") }.controlSize(.small)
            }
            if let note = model.filterNote { Text(note).font(.system(size: 11)).foregroundStyle(.secondary) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(model.listed, id: \.self) { repo in
                        Toggle(isOn: Binding(get: { model.chosen?.contains(repo) == true }, set: { _ in model.toggle(repo) })) {
                            Text(repo).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                        }
                        .toggleStyle(.checkbox).frame(height: 24)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 264)
            if model.chosen != nil {
                Button("Watch the last \(Watcher.recent) instead") { model.chosen = nil }.buttonStyle(.link).font(.system(size: 11))
            }
        }
        .padding(16)
        .frame(width: Board.width)
    }
}

/// A ring that spreads from the small window's dot while something runs. Core Animation draws it, so
/// the app itself does nothing meanwhile.
struct Ripple: NSViewRepresentable {
    func makeNSView(context: Context) -> RippleView { RippleView() }
    func updateNSView(_ view: RippleView, context: Context) {}
}

final class RippleView: NSView {
    private let ring = CALayer()
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; ring.opacity = 0; layer?.addSublayer(ring) }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        (ring.frame, ring.cornerRadius) = (bounds, bounds.width / 2)
        paint()
    }
    override func viewDidChangeEffectiveAppearance() { paint() }
    private func paint() { effectiveAppearance.performAsCurrentDrawingAppearance { ring.backgroundColor = NSColor(.work).cgColor } }

    override func viewDidMoveToWindow() {
        ring.removeAllAnimations()
        guard window != nil, !Motion.isStill else { return }
        let spread = CABasicAnimation(keyPath: "transform.scale")
        (spread.fromValue, spread.toValue) = (1, 2.6)
        let fade = CABasicAnimation(keyPath: "opacity")
        (fade.fromValue, fade.toValue) = (0.55, 0)
        let one = CAAnimationGroup()
        one.animations = [spread, fade]
        for part in [spread, fade] { part.duration = 1.4; part.timingFunction = .init(name: .easeOut) }
        one.duration = 2.6
        one.repeatCount = .infinity
        one.isRemovedOnCompletion = false
        one.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 30, preferred: 30)
        ring.add(one, forKey: "spread")
    }
}

struct Glass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

func open(_ url: String) {
    if let url = URL(string: url), url.scheme == "https" { NSWorkspace.shared.open(url) }
}
