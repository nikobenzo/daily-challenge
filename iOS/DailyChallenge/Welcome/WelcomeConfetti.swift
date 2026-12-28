import SwiftUI

/// A small burst of confetti for "Day 1 has begun": about forty flat pieces in the brand's
/// colours fall once from above the jug and are gone in two seconds. Nothing is drawn with
/// Reduce Motion, and no clock runs once it has finished.
struct WelcomeConfetti: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.trackerPopupVisible) private var visible
    @State private var started = Date()
    @State private var finished = false

    static let duration = 2.2
    static let pieces = 40

    var body: some View {
        Group {
            if !reduceMotion, !finished {
                TimelineView(.animation(paused: !visible)) { timeline in
                    let elapsed = timeline.date.timeIntervalSince(started)
                    Canvas { context, size in
                        Self.draw(&context, size: size, elapsed: elapsed)
                    }
                }
                .task {
                    try? await Task.sleep(for: .seconds(Self.duration))
                    finished = true
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// One piece: where it starts, how it flies and what it looks like. The same on every run.
    struct Piece {
        var x: Double, speedX: Double, speedY: Double, spin: Double, size: Double, colour: Int, round: Bool, delay: Double
    }

    static let layout: [Piece] = {
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next() -> Double {
            // SplitMix64: the same pieces on every launch, with nothing stored.
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }
        return (0..<pieces).map { index in
            Piece(x: 0.5 + (next() - 0.5) * 0.5, speedX: (next() - 0.5) * 1.1, speedY: -0.25 - next() * 0.5,
                  spin: (next() - 0.5) * 9, size: 7 + next() * 6, colour: index % 4, round: index % 3 == 0, delay: next() * 0.25)
        }
    }()

    static func draw(_ context: inout GraphicsContext, size: CGSize, elapsed: Double) {
        let colours = [Brand.accent, Brand.accentSoft, Brand.detail, Brand.text]
        for piece in layout {
            let t = elapsed - piece.delay
            guard t > 0, t < duration else { continue }
            // Thrown up and outwards, then pulled down.
            let x = (piece.x + piece.speedX * t * 0.45) * size.width
            let y = (0.3 + piece.speedY * t + 0.62 * t * t) * size.height
            let fade = min(1, max(0, (duration - piece.delay - t) / 0.6))
            var drawing = context
            drawing.opacity = fade
            drawing.translateBy(x: x, y: y)
            drawing.rotate(by: .radians(piece.spin * t))
            let rect = CGRect(x: -piece.size / 2, y: -piece.size / 4, width: piece.size, height: piece.size / 2)
            let shape = piece.round ? Path(ellipseIn: CGRect(x: -piece.size / 3, y: -piece.size / 3, width: piece.size / 1.5, height: piece.size / 1.5))
                : Path(roundedRect: rect, cornerRadius: 1.5)
            drawing.fill(shape, with: .color(colours[piece.colour]))
        }
    }
}
