import SwiftUI

/// The solid single-colour pictograms of the daily goals. The five the challenge starts with are
/// the drop, kettlebell, running shoe, apple and open book; the rest are the icons a person can
/// give a renamed goal (`GoalWords.icons`).
enum GoalPictogram: String, CaseIterable, Sendable {
    case drop, kettlebell, shoe, apple, book
    case run, cycle, swim, yoga, pilates, stretch, bookClosed, headphones, study, leaf

    /// The SF Symbol that draws it; nil for the ones drawn here (`KettlebellShape`, `AppleShape`).
    /// The fruit is drawn because Apple's own apple symbol is its trademark, and the kettlebell
    /// because its symbol is newer than the oldest iOS the app runs on.
    var systemName: String? {
        switch self {
        case .drop: "drop.fill"
        case .kettlebell, .apple: nil
        case .shoe: "shoe.fill"
        case .book: "book.fill"
        case .run: "figure.run"
        case .cycle: "figure.outdoor.cycle"
        case .swim: "figure.pool.swim"
        case .yoga: "figure.yoga"
        case .pilates: "figure.pilates"
        case .stretch: "figure.flexibility"
        case .bookClosed: "book.closed.fill"
        case .headphones: "headphones"
        case .study: "graduationcap.fill"
        case .leaf: "leaf.fill"
        }
    }
}

/// A glyph in the brand's one-colour style: a goal pictogram, or any SF Symbol by name.
enum Glyph: Equatable, Sendable {
    case pictogram(GoalPictogram)
    case symbol(String)
}

/// Draws a pictogram in the current foreground style, centred in a square box. Without a `size`
/// the box is 28 points and grows with Dynamic Type.
struct PictogramView: View {
    let glyph: Glyph
    var size: CGFloat?
    @ScaledMetric(relativeTo: .title3) private var scaledSize = Brand.Metric.pictogram

    init(_ pictogram: GoalPictogram, size: CGFloat? = nil) {
        glyph = .pictogram(pictogram)
        self.size = size
    }

    init(_ glyph: Glyph, size: CGFloat? = nil) {
        self.glyph = glyph
        self.size = size
    }

    var body: some View {
        let side = size ?? scaledSize
        Group {
            switch glyph {
            case .pictogram(.kettlebell): KettlebellShape().fill().padding(side * 0.04)
            case .pictogram(.apple): AppleShape().fill().padding(side * 0.04)
            // The shoe is the widest symbol; a little smaller, it weighs the same as the others.
            case .pictogram(.shoe): symbol("shoe.fill", side: side, scale: 0.68)
            case .pictogram(let pictogram): symbol(pictogram.systemName ?? "circle.fill", side: side)
            case .symbol(let name): symbol(name, side: side)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    /// Symbols are set by font size, so wide and narrow ones (the book, the drop) carry the same
    /// weight; the box only centres them.
    private func symbol(_ name: String, side: CGFloat, scale: CGFloat = 0.78) -> some View {
        Image(systemName: name).font(.system(size: side * scale, weight: .semibold))
            .frame(width: side, height: side)
    }
}

/// A kettlebell: a round weight with a thick loop handle. Drawn on a 24-unit grid.
struct KettlebellShape: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / 24
        var handle = Path()
        handle.move(to: CGPoint(x: 7.3, y: 11.2))
        handle.addCurve(to: CGPoint(x: 9.9, y: 3.3), control1: CGPoint(x: 6.2, y: 7.4), control2: CGPoint(x: 6.9, y: 3.3))
        handle.addLine(to: CGPoint(x: 14.1, y: 3.3))
        handle.addCurve(to: CGPoint(x: 16.7, y: 11.2), control1: CGPoint(x: 17.1, y: 3.3), control2: CGPoint(x: 17.8, y: 7.4))
        let loop = handle.strokedPath(StrokeStyle(lineWidth: 2.7, lineCap: .round, lineJoin: .round))
        var body = Path(ellipseIn: CGRect(x: 4.3, y: 7.9, width: 15.4, height: 14.6))
        // A slightly flat foot, so it stands.
        body.addRoundedRect(in: CGRect(x: 7.6, y: 19.6, width: 8.8, height: 3.2), cornerSize: CGSize(width: 1.4, height: 1.4))
        return loop.union(body)
            .applying(CGAffineTransform(scaleX: unit, y: unit))
            .offsetBy(dx: rect.midX - 12 * unit, dy: rect.midY - 12 * unit)
    }
}

/// An apple, the fruit: two shoulders with a dip between them, a narrower base and one leaf.
/// Drawn on a 24-unit grid.
struct AppleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / 24
        var apple = Path()
        apple.move(to: CGPoint(x: 12, y: 8.3))
        apple.addCurve(to: CGPoint(x: 17.3, y: 7.2), control1: CGPoint(x: 13.4, y: 7.3), control2: CGPoint(x: 15.5, y: 6.7))
        apple.addCurve(to: CGPoint(x: 20.6, y: 15.2), control1: CGPoint(x: 20.6, y: 8.2), control2: CGPoint(x: 21.6, y: 11.6))
        apple.addCurve(to: CGPoint(x: 14.8, y: 22.6), control1: CGPoint(x: 19.6, y: 18.9), control2: CGPoint(x: 17.3, y: 22.6))
        apple.addCurve(to: CGPoint(x: 12, y: 21.9), control1: CGPoint(x: 13.6, y: 22.6), control2: CGPoint(x: 13.1, y: 21.9))
        apple.addCurve(to: CGPoint(x: 9.2, y: 22.6), control1: CGPoint(x: 10.9, y: 21.9), control2: CGPoint(x: 10.4, y: 22.6))
        apple.addCurve(to: CGPoint(x: 3.4, y: 15.2), control1: CGPoint(x: 6.7, y: 22.6), control2: CGPoint(x: 4.4, y: 18.9))
        apple.addCurve(to: CGPoint(x: 6.7, y: 7.2), control1: CGPoint(x: 2.4, y: 11.6), control2: CGPoint(x: 3.4, y: 8.2))
        apple.addCurve(to: CGPoint(x: 12, y: 8.3), control1: CGPoint(x: 8.5, y: 6.7), control2: CGPoint(x: 10.6, y: 7.3))
        apple.closeSubpath()
        // The leaf, leaning right over the dip.
        apple.move(to: CGPoint(x: 12.2, y: 6.6))
        apple.addCurve(to: CGPoint(x: 16.9, y: 1.4), control1: CGPoint(x: 12, y: 3.6), control2: CGPoint(x: 14, y: 1.5))
        apple.addCurve(to: CGPoint(x: 12.2, y: 6.6), control1: CGPoint(x: 17.1, y: 4.4), control2: CGPoint(x: 15.1, y: 6.5))
        apple.closeSubpath()
        return apple
            .applying(CGAffineTransform(scaleX: unit, y: unit))
            .offsetBy(dx: rect.midX - 12 * unit, dy: rect.midY - 12 * unit)
    }
}

/// The Journey tab's winding path: one stroke that turns twice. Drawn on a 24-unit grid; stroke
/// it with a round cap, or use `WindingPathShape().strokedIcon()`.
struct WindingPathShape: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / 24
        var path = Path()
        path.move(to: CGPoint(x: 13.2, y: 4.6))
        path.addCurve(to: CGPoint(x: 17.6, y: 8.9), control1: CGPoint(x: 17.4, y: 3.4), control2: CGPoint(x: 20.6, y: 6.6))
        path.addCurve(to: CGPoint(x: 6.6, y: 14.4), control1: CGPoint(x: 14.4, y: 11.3), control2: CGPoint(x: 8.6, y: 12.2))
        path.addCurve(to: CGPoint(x: 10.4, y: 19.4), control1: CGPoint(x: 4.4, y: 16.9), control2: CGPoint(x: 6.4, y: 19.4))
        path.addLine(to: CGPoint(x: 20.2, y: 19.4))
        return path
            .applying(CGAffineTransform(scaleX: unit, y: unit))
            .offsetBy(dx: rect.midX - 12 * unit, dy: rect.midY - 12 * unit)
    }
}
