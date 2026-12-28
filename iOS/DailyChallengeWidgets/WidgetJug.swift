import SwiftUI
import WidgetKit

// The jug in the widgets: a still of the app's own 3D model (Brand.xcassets, docs/brand.md and
// design/brand-art/README.md), chosen from the day's water, or a flat one-colour shape where the
// system draws the widget without colour (the Lock Screen, StandBy at night).

/// Which still shows a day's water. Pure: the widget views and the tests share it.
enum WidgetJugLevel {
    /// Eighths of the day's own goal: 0 only at 0 ml, 8 only once the goal is reached, otherwise
    /// the nearest step from 1 to 7, with ties going to the lower step.
    static func step(millilitres: Int, goal: Int) -> Int {
        guard millilitres > 0 else { return 0 }
        guard goal > 0, millilitres < goal else { return 8 }
        let nearest = (16 * millilitres + goal - 1) / (2 * goal)
        return min(7, max(1, nearest))
    }

    /// The share of the goal that is in the jug, 0...1, for the one-colour shape and the rings.
    static func progress(millilitres: Int, goal: Int) -> Double {
        guard millilitres > 0 else { return 0 }
        guard goal > 0 else { return 1 }
        return min(1, Double(millilitres) / Double(goal))
    }

    /// Round like the app's progress ring, reserving 100 for the actual goal.
    static func percent(millilitres: Int, goal: Int) -> Int {
        guard millilitres > 0 else { return 0 }
        guard goal > 0, millilitres < goal else { return 100 }
        return min(99, (millilitres * 100 + goal / 2) / goal)
    }

    /// Glasses of `glass` ml still needed to reach the goal, rounded up; 0 once it is reached.
    static func glassesToGo(millilitres: Int, goal: Int, glass: Int) -> Int {
        let left = goal - max(0, millilitres)
        guard left > 0, glass > 0 else { return 0 }
        return (left + glass - 1) / glass
    }
}

/// One of the jug stills in Brand.xcassets. All were drawn on one canvas with one ground line,
/// so two stills drawn at one size stand on the same floor and a change of level never moves
/// the jug.
enum WidgetJugPicture: Equatable, Sendable {
    /// Standing at rest with `step` eighths of the goal in it (0...8).
    case fill(Int)
    /// The greeting: one boot kicked out. For a widget that asks to sign in or set up.
    case hello
    /// Asleep on its feet. For a widget with nothing to show.
    case sleep

    var asset: String {
        switch self {
        case .fill(let step): "JugFill\(min(8, max(0, step)))"
        case .hello: "JugHello"
        case .sleep: "JugSleep"
        }
    }

    /// The stills' shared canvas, in the pixels of design/brand-art/jug/jug.json.
    static let canvas = CGSize(width: 960, height: 1240)
    /// The row the boots stand on.
    static let groundLine: CGFloat = 1209
    /// The app's soft floor shadow on that canvas: its centre and size (`appShadow` in jug.json).
    static let shadowCentre = CGPoint(x: 440.2, y: 1178.5)
    static let shadowSize = CGSize(width: 412.5, height: 52.5)
    /// All nine water levels share the same box.
    static let standing = CGRect(x: 71, y: 303, width: 818, height: 906)

    /// The solid box of this still on the canvas: what the layout makes room for.
    var box: CGRect {
        switch self {
        case .fill: Self.standing
        case .hello: CGRect(x: 58, y: 176, width: 856, height: 1033)
        case .sleep: CGRect(x: 74, y: 343, width: 831, height: 866)
        }
    }
}

/// The jug, as large as the space it is given allows, standing on the bottom of that space.
/// In colour it is the still with the app's soft shadow under the boots; on a tinted or clear
/// Home Screen the still keeps its colours (the system allows a picture to); where only one
/// colour is drawn (the Lock Screen, StandBy at night) it is the flat shape.
struct WidgetJugView: View {
    let picture: WidgetJugPicture
    /// 0...1: the water level of the one-colour shape.
    var progress: Double = 0
    var alignment: Alignment = .bottom
    @WidgetInked private var ink
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let box = picture.box
            // Points per canvas pixel: the still's own box fits the space.
            let scale = max(0, min(proxy.size.width / box.width, proxy.size.height / box.height))
            Group {
                if ink.look == .vibrant {
                    WidgetJugGlyph(progress: progress)
                        .frame(width: box.width * scale, height: box.height * scale)
                } else {
                    still(scale: scale).id(picture.asset).transition(.opacity)
                }
            }
            .animation(reduceMotion ? WidgetMotion.dissolve : WidgetMotion.fill, value: picture)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: alignment)
        }
        .accessibilityHidden(true)
    }

    private func still(scale: CGFloat) -> some View {
        let box = picture.box
        // The app's shadow (an ellipse, blurred) drawn as a gradient that fades to its edge.
        let floor = CGSize(width: WidgetJugPicture.shadowSize.width * 1.25 * scale,
                           height: WidgetJugPicture.shadowSize.height * 2.2 * scale)
        return ZStack(alignment: .topLeading) {
            if ink.look == .fullColor {
                EllipticalGradient(stops: [.init(color: shadow, location: 0), .init(color: shadow, location: 0.25),
                                           .init(color: shadow.opacity(0), location: 1)],
                                   center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                    .frame(width: floor.width, height: floor.height)
                    .offset(x: (WidgetJugPicture.shadowCentre.x - box.minX) * scale - floor.width / 2,
                            y: (WidgetJugPicture.shadowCentre.y - box.minY) * scale - floor.height / 2)
            }
            Image(picture.asset)
                .resizable().interpolation(.high)
                // A tinted or clear Home Screen would otherwise flatten the picture to its outline.
                .widgetAccentedRenderingMode(.fullColor)
                .frame(width: WidgetJugPicture.canvas.width * scale, height: WidgetJugPicture.canvas.height * scale)
                .offset(x: -box.minX * scale, y: -box.minY * scale)
        }
        .frame(width: box.width * scale, height: box.height * scale, alignment: .topLeading)
    }

    private var shadow: Color {
        colorScheme == .dark ? Color.black.opacity(0.42) : Brand.Palette.cobalt.opacity(0.24)
    }
}

// MARK: The one-colour jug

/// The jug as a flat shape for the modes that draw one colour: pale glass with an outline, solid
/// water up to `progress`, solid handle, drop, eyes and boots. It follows the still's silhouette,
/// so the Lock Screen and the Home Screen show the same character.
struct WidgetJugGlyph: View {
    /// 0...1 of the day's goal.
    let progress: Double

    var body: some View {
        GeometryReader { proxy in
            // The outline never thinner than a hairline, never heavier than the shape can carry.
            let unit = WidgetJugShape.unit(in: CGRect(origin: .zero, size: proxy.size))
            ZStack {
                WidgetJugShape(part: .glass).fill(Color.white.opacity(0.3))
                WidgetJugShape(part: .glass).stroke(Color.white, lineWidth: max(1, unit * 0.09))
                WidgetJugShape(part: .water(progress)).fill(Color.white)
                WidgetJugShape(part: .solid).fill(Color.white)
            }
        }
        .aspectRatio(WidgetJugShape.box.width / WidgetJugShape.box.height, contentMode: .fit)
        .widgetAccentable()
        .accessibilityHidden(true)
    }
}

/// The parts of the one-colour jug. Drawn in units of the belly's radius around the belly's
/// centre, then fitted into the rectangle standing on its bottom edge.
struct WidgetJugShape: Shape {
    enum Part: Equatable {
        /// The belly and the collar up to the spout, with the pupils left open.
        case glass
        /// The same, below the waterline of this share of the goal (0...1).
        case water(Double)
        /// The handle, the drop on the lip, the eyes around their pupils, the legs and the boots.
        case solid
    }

    let part: Part

    /// The whole jug's box in belly radii: from the drop to the handle, from the spout to the soles.
    static let box = CGRect(x: -1.41, y: -1.56, width: 3.18, height: 3.32)

    /// Points per belly radius when the jug is fitted into `rect`.
    static func unit(in rect: CGRect) -> CGFloat {
        max(0, min(rect.width / box.width, rect.height / box.height))
    }

    /// The waterline in belly radii below the centre: the bottom of the belly when empty, just
    /// under the collar when the goal is reached, as in the stills.
    static func waterline(_ progress: Double) -> CGFloat {
        1 - 1.69 * CGFloat(min(1, max(0, progress)))
    }

    func path(in rect: CGRect) -> Path {
        let unit = Self.unit(in: rect)
        let path: Path
        switch part {
        case .glass:
            path = Self.glass
        case .water(let progress):
            guard progress > 0 else { return Path() }
            // A first glass shows as a clear sliver, not a hairline.
            let line = min(Self.waterline(progress), 0.72)
            path = Self.glass.intersection(Path(CGRect(x: -2, y: line, width: 4, height: 2)))
        case .solid:
            path = Self.solid
        }
        // Centred left to right, standing on the bottom edge.
        return path
            .applying(CGAffineTransform(scaleX: unit, y: unit))
            .offsetBy(dx: rect.midX - Self.box.midX * unit, dy: rect.maxY - Self.box.maxY * unit)
    }

    private static let belly = Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2))

    /// Two oval eyes close together under the lip, each with a pupil looking ahead.
    private static let eyes: Path = {
        var eyes = Path(ellipseIn: CGRect(x: -0.84, y: -0.74, width: 0.36, height: 0.45))
        eyes.addEllipse(in: CGRect(x: -0.44, y: -0.72, width: 0.36, height: 0.45))
        return eyes
    }()

    private static let pupils: Path = {
        var pupils = Path(ellipseIn: CGRect(x: -0.70, y: -0.58, width: 0.17, height: 0.21))
        pupils.addEllipse(in: CGRect(x: -0.30, y: -0.56, width: 0.17, height: 0.21))
        return pupils
    }()

    private static let glass: Path = {
        // The collar: up the left shoulder to the spout's tip, along the rim, down to the right shoulder.
        var collar = Path()
        collar.move(to: CGPoint(x: -0.80, y: -0.60))
        collar.addQuadCurve(to: CGPoint(x: -1.12, y: -1.56), control: CGPoint(x: -0.78, y: -1.12))
        collar.addQuadCurve(to: CGPoint(x: 0.88, y: -1.06), control: CGPoint(x: -0.20, y: -0.98))
        collar.addQuadCurve(to: CGPoint(x: 0.80, y: -0.60), control: CGPoint(x: 0.93, y: -0.84))
        collar.closeSubpath()
        return belly.union(collar).subtracting(pupils)
    }()

    private static let solid: Path = {
        // The handle: a thick loop on the right, ending where it meets the glass.
        let loop = Path(ellipseIn: CGRect(x: 0.80, y: -1.04, width: 0.84, height: 1.24))
            .strokedPath(StrokeStyle(lineWidth: 0.27))
        var solid = loop.subtracting(belly)
        // The drop hanging from the lip.
        var drop = Path()
        drop.move(to: CGPoint(x: -1.24, y: -1.50))
        drop.addCurve(to: CGPoint(x: -1.27, y: -1.02), control1: CGPoint(x: -1.02, y: -1.24), control2: CGPoint(x: -1.08, y: -1.02))
        drop.addCurve(to: CGPoint(x: -1.24, y: -1.50), control1: CGPoint(x: -1.47, y: -1.02), control2: CGPoint(x: -1.45, y: -1.26))
        drop.closeSubpath()
        solid = solid.union(drop).union(eyes.subtracting(pupils))
        // Two short legs in boots: a rolled cuff, then the foot wider on a flat sole.
        for centre in [-0.44, 0.44] as [CGFloat] {
            let leg = Path(CGRect(x: centre - 0.12, y: 0.86, width: 0.24, height: 0.5))
            let cuff = Path(roundedRect: CGRect(x: centre - 0.24, y: 1.20, width: 0.48, height: 0.2),
                            cornerSize: CGSize(width: 0.08, height: 0.08))
            let foot = Path(roundedRect: CGRect(x: centre - 0.33, y: 1.32, width: 0.66, height: 0.44),
                            cornerRadii: RectangleCornerRadii(topLeading: 0.22, bottomLeading: 0.07, bottomTrailing: 0.07, topTrailing: 0.22))
            solid = solid.union(leg.subtracting(belly)).union(cuff).union(foot)
        }
        return solid
    }()
}
