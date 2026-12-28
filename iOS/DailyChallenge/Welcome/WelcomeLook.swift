import SwiftUI

/// The welcome's own look on top of the brand layer: the ground that warms through one day, the
/// one oversized headline, and the motion of a hand-over.
enum WelcomeLook {
    // MARK: One day passes

    /// The flat ground of each scene: Pearl in Light and Ink in Dark, with a very soft tint that
    /// moves from dawn to dusk and is the app's own ground again on the last scene. Still flat
    /// (no gradient), and every brand text colour keeps its contrast on each of them
    /// (`WelcomeTests`).
    static let grounds: [Brand.Tone.Pair] = [
        (0xF9F8FB, 0x191F36),   // 1 dawn
        (0xFCF8F1, 0x1A2033),   // 2 morning
        (0xF6F9FE, 0x101E3D),   // 3 midday
        (0xFCF8EF, 0x1B2033),   // 4 late afternoon
        (0xF6F5FC, 0x171F3D),   // 5 dusk
        Brand.Tone.ground,      // 6 the app's own ground
    ]

    static func groundTone(_ scene: Int) -> Brand.Tone.Pair {
        grounds[min(grounds.count, max(1, scene)) - 1]
    }

    static func ground(_ scene: Int) -> Color { Brand.role(groundTone(scene)) }

    // MARK: Type

    /// "Hello." is set larger than the brand's `hero`, as the approved first scene draws it:
    /// about two thirds of the screen's width.
    static let helloSize: CGFloat = 110
    static let helloTracking: CGFloat = -5

    // MARK: Motion

    /// One scene handing its object to the next: well under a second, no bounce.
    static let handOver = Animation.smooth(duration: 0.55)
    /// The same change with Reduce Motion: a plain cross-fade.
    static let crossFade = Animation.easeInOut(duration: 0.3)
    static let pour = Animation.snappy(duration: 0.35)

    static func change(reduceMotion: Bool) -> Animation { reduceMotion ? crossFade : handOver }
}

/// The curve two scenes share: the arc of the day (scene 4) unrolls into the 75-step path
/// (scene 5). Both are described in a unit square and sampled at the same number of points, so
/// one can be drawn turning into the other.
enum WelcomeTrail {
    static let samples = 120
    /// Where the five rings sit along the arc, 0 at its left foot and 1 at its right.
    static let ringPositions: [CGFloat] = [0.07, 0.285, 0.5, 0.715, 0.93]
    static let milestones = [1, 3, 7, 14, 21, 30, 45, 60, 75]

    /// The arc of the day: up from the left horizon, over the top, down to the right.
    static func arc(_ t: CGFloat) -> CGPoint {
        let angle = CGFloat.pi * (1 - t)
        return CGPoint(x: 0.5 + 0.44 * cos(angle), y: 0.92 - 0.8 * sin(angle))
    }

    /// The nine milestones in a unit square: three rows, read from the bottom left upwards, each
    /// row running the other way, as a path winds up a hill.
    static let stops: [CGPoint] = {
        let columns: [CGFloat] = [0.17, 0.5, 0.83], rows: [CGFloat] = [0.84, 0.5, 0.16]
        return (0..<9).map { index in
            let row = index / 3, column = row == 1 ? 2 - index % 3 : index % 3
            return CGPoint(x: columns[column], y: rows[row])
        }
    }()

    /// The winding path through the stops: straight along a row, a round turn up to the next.
    static let path: [CGPoint] = {
        let left = stops[0].x, right = stops[2].x
        let rows = [stops[0].y, stops[3].y, stops[6].y]
        let radius = (rows[0] - rows[1]) / 2
        var points: [CGPoint] = []
        let turn = 24
        func line(from: CGPoint, to: CGPoint, steps: Int) {
            for step in 0..<steps {
                let t = CGFloat(step) / CGFloat(steps)
                points.append(CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
            }
        }
        func bend(centre: CGPoint, rightSide: Bool) {
            for step in 0..<turn {
                let t = CGFloat(step) / CGFloat(turn)
                let angle = CGFloat.pi / 2 - CGFloat.pi * t
                points.append(CGPoint(x: centre.x + (rightSide ? 1 : -1) * 0.34 * radius * 2 * cos(angle),
                                      y: centre.y + radius * sin(angle)))
            }
        }
        line(from: CGPoint(x: left, y: rows[0]), to: CGPoint(x: right, y: rows[0]), steps: 24)
        bend(centre: CGPoint(x: right, y: rows[0] - radius), rightSide: true)
        line(from: CGPoint(x: right, y: rows[1]), to: CGPoint(x: left, y: rows[1]), steps: 24)
        bend(centre: CGPoint(x: left, y: rows[1] - radius), rightSide: false)
        line(from: CGPoint(x: left, y: rows[2]), to: CGPoint(x: right, y: rows[2]), steps: 24)
        points.append(CGPoint(x: right, y: rows[2]))
        return resample(points, count: samples)
    }()

    static let arcPoints: [CGPoint] = (0..<samples).map { arc(CGFloat($0) / CGFloat(samples - 1)) }

    /// The same curve at evenly spaced lengths, so each point of the arc has one of the path.
    static func resample(_ points: [CGPoint], count: Int) -> [CGPoint] {
        guard points.count > 1, count > 1 else { return points }
        var lengths: [CGFloat] = [0]
        for index in 1..<points.count {
            lengths.append(lengths[index - 1] + hypot(points[index].x - points[index - 1].x, points[index].y - points[index - 1].y))
        }
        let total = lengths.last ?? 0
        var result: [CGPoint] = [], segment = 1
        for step in 0..<count {
            let target = total * CGFloat(step) / CGFloat(count - 1)
            while segment < points.count - 1, lengths[segment] < target { segment += 1 }
            let span = lengths[segment] - lengths[segment - 1]
            let t = span > 0 ? (target - lengths[segment - 1]) / span : 0
            result.append(CGPoint(x: points[segment - 1].x + (points[segment].x - points[segment - 1].x) * t,
                                  y: points[segment - 1].y + (points[segment].y - points[segment - 1].y) * t))
        }
        return result
    }
}

/// The arc (`unrolled` 0) turning into the winding path (`unrolled` 1), drawn in its own rectangle.
struct WelcomeTrailShape: Shape {
    var unrolled: CGFloat

    var animatableData: CGFloat {
        get { unrolled }
        set { unrolled = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let amount = min(1, max(0, unrolled))
        var path = Path()
        for index in 0..<WelcomeTrail.samples {
            let from = WelcomeTrail.arcPoints[index], to = WelcomeTrail.path[index]
            let point = CGPoint(x: rect.minX + (from.x + (to.x - from.x) * amount) * rect.width,
                                y: rect.minY + (from.y + (to.y - from.y) * amount) * rect.height)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}
