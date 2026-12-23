import AppKit

/// The duck and its ducklings, drawn dot by dot. Each letter below is one square dot; all of them
/// look to the right, and are mirrored to go left.
struct Pose: Hashable {
    enum Bird { case duck, duckling }
    enum Feet { case both, first, second, tucked }
    enum Beak { case closed, open }

    var bird = Bird.duck
    var feet = Feet.both
    var beak = Beak.closed
    var isBlinking = false
    var hasWingsUp = false
    /// Sitting down: feet hidden, body on the ground.
    var isSitting = false
    /// Rows the body is squeezed by before a hop.
    var isCrouching = false
    var isLeft = false
    /// Asleep, with one z or two.
    var snore = 0

    static let grid = CGSize(width: 22, height: 20)

    private static let duck = [
        ".........gggg....",
        "........gggggg...",
        "........hggkgg...",
        "........hggggoooo",
        "........hgggggoo.",
        ".........wwww....",
        "b.......cccccc...",
        "bb.....cccccccc..",
        "abbbbbbbbbbcccc..",
        ".abbttttttbbccc..",
        ".aabbttttbbbbcc..",
        "..aaabbbbbbbbb...",
        "...aaaaaaaaaa....",
    ]
    private static let duckling = [
        "....yyy..",
        "...yyyyy.",
        "...yykyoo",
        "...yyyyy.",
        "y.yyyyy..",
        "yyyzzyyy.",
        ".zyyyyyy.",
        "..zzzzz..",
    ]
    private static let inks: [Character: UInt32] = [
        "g": 0x2F9E62, "h": 0x1F7A4A, "k": 0x14231B, "o": 0xF6A21B, "w": 0xFFFFFF,
        "c": 0x9A5B3A, "b": 0xCDB89A, "a": 0xA58F72, "t": 0x8C7558, "y": 0xFFD23F, "z": 0xE8AE22,
    ]

    /// One image dot for each dot of the grid; the layer enlarges it without smoothing.
    var image: CGImage {
        let (wide, high) = (Int(Pose.grid.width), Int(Pose.grid.height))
        let context = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        if isLeft { context.translateBy(x: CGFloat(wide), y: 0); context.scaleBy(x: -1, y: 1) }
        func dot(_ x: Int, _ y: Int, _ ink: Character) {
            guard let hex = Pose.inks[ink] else { return }
            context.setFillColor(CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1))
            context.fill(CGRect(x: x, y: y, width: 1, height: 1))
        }
        var rows = bird == .duck ? Pose.duck : Pose.duckling
        if isCrouching { rows.remove(at: bird == .duck ? 10 : 6) }
        let left = (wide - rows[0].count) / 2
        // Two rows of feet, except where they are hidden.
        let ground = isSitting ? 0 : isCrouching ? 1 : bird == .duck ? 2 : 1
        let legs = bird == .duck ? [5, 9] : [3, 5]
        if !isSitting {
            for (at, x) in legs.enumerated() {
                let isLifted = feet == .tucked || (feet == .first && at == 0) || (feet == .second && at == 1)
                if bird == .duck {
                    if !isCrouching { dot(left + x, 1, "o") }
                    if !isLifted { for foot in 0..<3 { dot(left + x + foot, 0, "o") } }
                } else if !isLifted {
                    dot(left + x, 0, "o")
                }
            }
        }
        for (at, row) in rows.enumerated() {
            for (x, ink) in row.enumerated() {
                let isClosed = ink == "k" && (isBlinking || snore > 0)
                dot(left + x, ground + rows.count - 1 - at, isClosed ? (bird == .duck ? "h" : "z") : ink)
            }
        }
        let top = ground + rows.count - 1
        if beak == .open {
            // The lower half drops, and the dark of the mouth shows between.
            let mouth = bird == .duck ? (x: 13, y: top - 4) : (x: 7, y: top - 3)
            if bird == .duck { dot(left + 14, mouth.y, "k"); dot(left + 15, mouth.y, "k"); for x in 13...15 { dot(left + x, mouth.y - 1, "o") } } else { dot(left + mouth.x + 1, mouth.y, "o") }
        }
        if hasWingsUp {
            let wing = bird == .duck ? ["t.....", "tt....", "ttt...", ".ttt..", ".tttt.", "..ttt."] : ["z..", "zz.", ".zz"]
            let foot = bird == .duck ? (x: 2, y: top - 9) : (x: 1, y: top - 5)
            for (at, row) in wing.enumerated() { for (x, ink) in row.enumerated() { dot(left + foot.x + x, foot.y + wing.count - 1 - at, ink) } }
        }
        return context.makeImage()!
    }

    /// The duck alone, for the menu bar, which colours it itself.
    static func mark(_ dot: CGFloat) -> NSImage {
        let rows = Pose.duck
        let image = NSImage(size: NSSize(width: 17 * dot, height: CGFloat(rows.count) * dot), flipped: true) { _ in
            for (y, row) in rows.enumerated() {
                for (x, ink) in row.enumerated() where ink != "." && ink != "k" && ink != "w" {
                    NSColor.black.withAlphaComponent("bat".contains(ink) ? 0.7 : 1).setFill()
                    NSRect(x: CGFloat(x) * dot, y: CGFloat(y) * dot, width: dot, height: dot).fill()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

private func canvas(_ width: Int, _ height: Int) -> CGContext {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .none
    return context
}

private func write(_ context: CGContext, to path: String) throws {
    try NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

/// `--poses out.png`: every drawing side by side, on dark and on light.
func drawPoses(to path: String) throws {
    let duck: [Pose] = [Pose(), Pose(isBlinking: true), Pose(feet: .first), Pose(feet: .second), Pose(isCrouching: true), Pose(feet: .tucked, hasWingsUp: true), Pose(beak: .open), Pose(isSitting: true, snore: 1), Pose(isLeft: true)]
    let all = duck + duck.map { var small = $0; small.bird = .duckling; return small }
    let dot = 7, wide = Int(Pose.grid.width) * dot, high = Int(Pose.grid.height) * dot
    let context = canvas(wide * duck.count, high * 4)
    for (at, pose) in (all + all).enumerated() {
        let (column, row) = (at % duck.count, at / duck.count)
        if column == 0 {
            context.setFillColor(CGColor(gray: row < 2 ? 0.17 : 0.93, alpha: 1))
            context.fill(CGRect(x: 0, y: (3 - row) * high, width: context.width, height: high))
        }
        context.draw(pose.image, in: CGRect(x: column * wide, y: (3 - row) * high + dot, width: wide, height: high))
    }
    try write(context, to: path)
}

/// `--icon out.png`: a duck with two ducklings in line, on water.
func drawIcon(to path: String) throws {
    let context = canvas(1024, 1024)
    let plate = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    context.addPath(plate)
    context.clip()
    let sky = [CGColor(srgbRed: 0.75, green: 0.92, blue: 0.98, alpha: 1), CGColor(srgbRed: 0.45, green: 0.77, blue: 0.93, alpha: 1)] as CFArray
    context.drawLinearGradient(CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: sky, locations: [0, 1])!, start: CGPoint(x: 0, y: 330), end: CGPoint(x: 0, y: 924), options: .drawsBeforeStartLocation)
    let dot = 26
    func put(_ pose: Pose, _ x: Int) { context.draw(pose.image, in: CGRect(x: x, y: 330, width: Int(Pose.grid.width) * dot, height: Int(Pose.grid.height) * dot)) }
    put(Pose(bird: .duckling, isSitting: true), -13)
    put(Pose(isSitting: true), 353)
    // The water, with its light edge broken like a line of dots.
    context.setFillColor(CGColor(srgbRed: 0.15, green: 0.49, blue: 0.88, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 1024, height: 330 + dot))
    context.setFillColor(CGColor(srgbRed: 0.40, green: 0.70, blue: 0.97, alpha: 1))
    for (x, wide, y) in [(4, 9, 0), (15, 5, 0), (22, 11, 0), (35, 3, 0), (8, 5, -4), (24, 7, -4), (13, 6, -7), (30, 4, -7)] {
        context.fill(CGRect(x: x * dot, y: 330 + y * dot, width: wide * dot, height: dot))
    }
    try write(context, to: path)
}
