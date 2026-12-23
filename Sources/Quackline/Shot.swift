import AppKit
import SwiftUI

/// `--shot out.png --state state.json [--light] [--mini] [--open owner/name] [--choose] [--duck] [--film folder]`: draws the
/// window to a file, for the README and for looking at a change.
@MainActor func shoot(_ args: [String]) async throws {
    func value(_ name: String) -> String? { args.firstIndex(of: name).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } }
    let cache = try JSONDecoder().decode(Watcher.Cache.self, from: Data(contentsOf: URL(fileURLWithPath: value("--state")!)))
    let model = Model(watcher: Watcher { _, _ in Answer() }, isShot: true)
    model.openLane = value("--open")
    let trouble: Trouble? = switch value("--trouble") { case "tool": .noTool; case "login": .signedOut; case nil: nil; case let text?: .other(text) }
    model.snapshot = Snapshot(cache, cache.runs.keys.sorted(), isSaving: false, trouble: trouble)
    model.now = cache.at
    model.choices = cache.choices.values.first?.value ?? []
    let host = NSHostingView(rootView: Board(model: model) {})
    let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: args.contains("--light") ? .aqua : .darkAqua)
    window.backgroundColor = .clear
    window.contentView = host
    model.isMini = args.contains("--mini")
    model.chosen = cache.runs.keys.sorted()
    model.isChoosing = args.contains("--choose")
    try await Task.sleep(for: .milliseconds(300))

    let size = host.fittingSize
    window.setContentSize(size)
    host.layoutSubtreeIfNeeded()
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = size
    host.cacheDisplay(in: host.bounds, to: bitmap)
    let picture = bitmap.cgImage!

    /// The window with the line on its edge, `time` seconds into a walk there and back.
    func frame(_ time: Double) -> CGImage {
        let context = CGContext(data: nil, width: picture.width, height: picture.height + 80, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.interpolationQuality = .none
        context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        // Each one walks where the one before it walked a moment ago.
        func put(_ bird: Pose.Bird, late: Double) {
            let at = (time - late + walk).truncatingRemainder(dividingBy: walk)
            let isBack = at >= walk / 2
            let x = size.width - 64 - 34 * (isBack ? at - walk / 2 : walk / 2 - at)
            let feet: [Pose.Feet] = [.first, .both, .second, .both]
            let pose = Pose(bird: bird, feet: feet[Int(at * 10) % 4], isLeft: isBack)
            let (wide, high) = (Pose.grid.width * 4, Pose.grid.height * 4)
            context.draw(pose.image, in: CGRect(x: (x * 2).rounded() - wide / 2, y: size.height * 2 - 2, width: wide, height: high))
        }
        for at in (0..<min(model.waiting, Flock.room(size.width, dot: 2))).reversed() { put(.duckling, late: Double(Flock.lead + Flock.gap * CGFloat(at)) * 2 / 34) }
        put(.duck, late: 0)
        return context.makeImage()!
    }

    let walk = 9.6
    func write(_ image: CGImage, _ path: String) throws {
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    }
    if let folder = value("--film") {
        // The whole window once, then only the strip in which something moves; scripts/film.py joins them.
        for at in 0..<Int(walk * 10) {
            let whole = frame(Double(at) / 10)
            try write(at == 0 ? whole : whole.cropping(to: CGRect(x: 0, y: 0, width: whole.width, height: 84))!, String(format: "%@/%03d.png", folder, at))
        }
    }
    try write(args.contains("--duck") ? frame(walk / 2 - 0.2) : picture, value("--shot")!)
}
