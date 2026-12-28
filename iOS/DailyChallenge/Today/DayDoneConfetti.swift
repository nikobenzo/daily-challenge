import SwiftUI

/// The paper and the water of "Day is done": a few ribbons of confetti in Vermilion and Glacier
/// that fly in and come to rest around the jug, and five drops that rise from the jug, arc over it
/// and fall into the streak count. Everything is worked out from the time since the celebration
/// began, so a moment of it can be held for a capture, and the last moment is the settled picture.
struct DayDoneConfetti: View {
    let confetti: DayDoneModel.Ending.Confetti
    let drops: DayDoneModel.Ending.Drops
    /// How many ribbons: a few on an ordinary day, more on the last one.
    let pieces: Int
    /// Changes the scatter from day to day.
    let seed: Int
    /// The jug's slot and the middle of the streak count, in this view's coordinates.
    let jug: CGRect
    let target: CGPoint
    /// Seconds since the celebration began. Nil: the settled picture, with the drops held in their arc.
    let time: Double?
    @Environment(\.colorScheme) private var colorScheme

    /// When the last ribbon has come to rest and the last drop has landed.
    static let length = 3.2
    /// When the drops reach the streak count: the count rolls up then.
    static let dropsLand = 1.75

    var body: some View {
        Canvas { context, size in
            guard jug.width > 0 else { return }
            // Keep the ribbons between the words, including while they are falling in.
            context.drawLayer { layer in
                layer.clip(to: Path(CGRect(x: 0, y: jug.minY - jug.height * 0.21,
                                           width: size.width, height: jug.height * 1.21)))
                for ribbon in Self.ribbons(confetti, count: pieces, seed: seed, jug: jug, in: size) {
                    draw(ribbon, at: time, in: &layer)
                }
            }
            for drop in Self.drops(drops, jug: jug, target: target) {
                draw(drop, at: time, in: &context)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Ribbons

    struct Ribbon: Equatable {
        var origin: CGPoint
        var rest: CGPoint
        /// Seconds before it starts, and seconds it flies.
        var delay: Double
        var flight: Double
        /// How high above the straight line it arcs, in points (negative: it sags, as falling paper does).
        var lift: CGFloat
        var sway: CGFloat
        var length: CGFloat
        var width: CGFloat
        /// How far the ribbon curls, and whether it is an S.
        var curl: CGFloat
        var twisted: Bool
        var angle: Double
        var turns: Double
        var red: Bool
    }

    /// The ribbons settle along both sides of the jug, clear of its boots and the five drops.
    static func ribbons(_ confetti: DayDoneModel.Ending.Confetti, count: Int, seed: Int, jug: CGRect, in size: CGSize) -> [Ribbon] {
        var random = Scatter(seed: seed)
        let centre = CGPoint(x: jug.midX, y: jug.midY)
        return (0..<count).map { index in
            let left = index.isMultiple(of: 2)
            let rows = left ? (count + 1) / 2 : count / 2
            let fraction = CGFloat(index / 2) / CGFloat(max(rows - 1, 1))
            let reach = jug.width * random.next(0.51...0.66)
            let x = centre.x + (left ? -reach : reach)
            let rest = CGPoint(x: min(max(x, 22), size.width - 22),
                               y: jug.minY + (fraction * 0.92 + random.next(-0.05...0.02)) * jug.height)
            let origin: CGPoint
            let lift: CGFloat
            switch confetti {
            case .burst:
                origin = CGPoint(x: centre.x, y: jug.minY + jug.height * 0.3)
                lift = 60
            case .rain:
                origin = CGPoint(x: rest.x + random.next(-40...40), y: -30)
                lift = -20
            case .sides:
                origin = CGPoint(x: rest.x < centre.x ? -24 : size.width + 24, y: jug.maxY - jug.height * 0.2)
                lift = 150
            case .fountain:
                origin = CGPoint(x: centre.x + random.next(-20...20), y: jug.maxY)
                lift = 220
            }
            return Ribbon(origin: origin, rest: rest, delay: random.next(0...0.35), flight: random.next(1.1...1.9), lift: lift,
                          sway: random.next(8...22), length: random.next(26...40), width: random.next(7...9.5),
                          curl: random.next(8...15), twisted: index % 3 == 1, angle: random.next(0...(2 * .pi)),
                          turns: random.next(1.2...2.6) * (left ? 1 : -1), red: left == (index / 2).isMultiple(of: 2))
        }
    }

    private func draw(_ ribbon: Ribbon, at time: Double?, in context: inout GraphicsContext) {
        // 0 at the start of its flight, 1 at rest.
        let passed = time.map { min(1, max(0, ($0 - ribbon.delay) / ribbon.flight)) } ?? 1
        guard passed > 0 else { return }
        let eased = 1 - pow(1 - passed, 3)
        let arc = sin(.pi * passed) * ribbon.lift
        let x = ribbon.origin.x + (ribbon.rest.x - ribbon.origin.x) * eased + sin(passed * 9 + ribbon.angle) * ribbon.sway * (1 - passed)
        let y = ribbon.origin.y + (ribbon.rest.y - ribbon.origin.y) * eased - arc
        let angle = ribbon.angle + ribbon.turns * 2 * .pi * pow(1 - passed, 2)

        var path = Path()
        let half = ribbon.length / 2
        path.move(to: CGPoint(x: -half, y: 0))
        if ribbon.twisted {
            path.addCurve(to: CGPoint(x: half, y: 0), control1: CGPoint(x: -half / 3, y: -ribbon.curl * 1.6),
                          control2: CGPoint(x: half / 3, y: ribbon.curl * 1.6))
        } else {
            path.addQuadCurve(to: CGPoint(x: half, y: 0), control: CGPoint(x: 0, y: -ribbon.curl * 1.7))
        }
        var layer = context
        layer.translateBy(x: x, y: y)
        layer.rotate(by: .radians(angle))
        layer.opacity = min(1, passed * 6)
        let stroke = StrokeStyle(lineWidth: ribbon.width, lineCap: .butt, lineJoin: .round)
        layer.stroke(path, with: .color(ribbon.red ? Brand.Palette.vermilion : Brand.Palette.glacier), style: stroke)
        // The far end is the ribbon's other side, a shade deeper: one flat hint of its curl.
        layer.stroke(path.trimmedPath(from: 0.62, to: 1), with: .color(Color(uiColor: Brand.hex(ribbon.red ? 0xC42A1C : 0x7FAEF2))),
                     style: stroke)
    }

    // MARK: Drops

    struct Drop: Equatable {
        var origin: CGPoint
        /// Where it hangs for a moment, in the arc over the jug, and how it leans there.
        var apex: CGPoint
        var lean: Double
        var landing: CGPoint
        var size: CGFloat
        var delay: Double
    }

    /// Five drops. They leave the middle of the jug's rim, spread into an arc over it (largest in
    /// the middle, as in the design) and fall into the streak count.
    static func drops(_ style: DayDoneModel.Ending.Drops, jug: CGRect, target: CGPoint) -> [Drop] {
        let sizes: [CGFloat] = [0.62, 0.82, 1, 0.84, 0.7]
        let rim = CGPoint(x: jug.midX - jug.width * 0.04, y: jug.minY + jug.height * 0.2)
        return (0..<5).map { index in
            let place = CGFloat(index - 2)
            let apex = CGPoint(x: jug.midX + place * jug.width * 0.15 - jug.width * 0.02,
                               y: jug.minY - jug.height * 0.115 + place * place * jug.height * 0.024)
            let order: Int = switch style {
            case .leftToRight: index
            case .rightToLeft: 4 - index
            case .fountain: [2, 1, 3, 0, 4].firstIndex(of: index) ?? index
            }
            return Drop(origin: rim, apex: apex, lean: Double(place) * 0.42 + 0.25,
                        landing: CGPoint(x: target.x + place * 16, y: target.y), size: jug.width * 0.077 * sizes[index],
                        delay: Double(order) * 0.07)
        }
    }

    /// The moments of a drop's flight, in seconds after its own start.
    private static let rise = 0.55, hang = 0.5, fall = 0.6

    private func draw(_ drop: Drop, at time: Double?, in context: inout GraphicsContext) {
        var position = drop.apex, scale: CGFloat = 1, opacity = 1.0, lean = drop.lean
        if let time {
            let own = time - drop.delay
            guard own > 0 else { return }
            if own < Self.rise {
                let passed = own / Self.rise, eased = 1 - pow(1 - passed, 3)
                position = CGPoint(x: drop.origin.x + (drop.apex.x - drop.origin.x) * eased,
                                   y: drop.origin.y + (drop.apex.y - drop.origin.y) * eased)
                scale = 0.4 + 0.6 * eased
                lean = drop.lean * eased
            } else if own < Self.rise + Self.hang {
                // It hangs, sinking a little, as a thrown drop does at the top.
                let passed = (own - Self.rise) / Self.hang
                position.y += passed * passed * 6
            } else {
                let passed = min(1, (own - Self.rise - Self.hang) / Self.fall), eased = passed * passed
                guard passed < 1 else { return }
                position = CGPoint(x: drop.apex.x + (drop.landing.x - drop.apex.x) * eased,
                                   y: drop.apex.y + 6 + (drop.landing.y - drop.apex.y - 6) * eased)
                // Falling, it points the way it goes: tip up, round end first.
                lean = drop.lean * (1 - passed)
                scale = 1 - 0.5 * eased
                opacity = passed > 0.85 ? (1 - passed) / 0.15 : 1
            }
        }
        let half = drop.size * scale
        var layer = context
        layer.translateBy(x: position.x, y: position.y)
        layer.rotate(by: .radians(lean))
        layer.opacity = opacity
        layer.fill(Self.dropShape.applying(CGAffineTransform(scaleX: half, y: half)), with: .color(water))
        // One soft light on its shoulder, as on the jug.
        let light = Path(ellipseIn: CGRect(x: -0.34 * half, y: -0.02 * half, width: 0.3 * half, height: 0.46 * half))
        layer.fill(light, with: .color(.white.opacity(0.38)))
    }

    /// The water's blue: Cobalt, and a lighter step of it on the dark ground, where Cobalt sinks in.
    private var water: Color { colorScheme == .dark ? Color(uiColor: Brand.hex(0x4A78FF)) : Brand.Palette.cobalt }

    /// A drop about two units high, its tip at the top and its middle at the origin.
    private static let dropShape: Path = {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: -1.15))
        path.addCurve(to: CGPoint(x: 0.66, y: 0.36), control1: CGPoint(x: 0.14, y: -0.62), control2: CGPoint(x: 0.66, y: -0.1))
        path.addArc(center: CGPoint(x: 0, y: 0.36), radius: 0.66, startAngle: .zero, endAngle: .degrees(180), clockwise: false)
        path.addCurve(to: CGPoint(x: 0, y: -1.15), control1: CGPoint(x: -0.66, y: -0.1), control2: CGPoint(x: -0.14, y: -0.62))
        path.closeSubpath()
        return path
    }()
}

/// A small repeatable scatter: the same day gets the same confetti on every device and every replay.
private struct Scatter {
    private var state: UInt64

    init(seed: Int) { state = UInt64(truncatingIfNeeded: seed) &* 0x9E37_79B9_7F4A_7C15 &+ 0xD1B5_4A32_D192_ED03 }

    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((value ^ (value >> 31)) >> 11) / Double(1 << 53)
    }

    mutating func next(_ range: ClosedRange<Double>) -> Double { range.lowerBound + next() * (range.upperBound - range.lowerBound) }

    mutating func next(_ range: ClosedRange<CGFloat>) -> CGFloat { CGFloat(next(Double(range.lowerBound)...Double(range.upperBound))) }
}
