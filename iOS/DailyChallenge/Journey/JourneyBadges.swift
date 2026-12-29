import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// One of the nine streak badges: the picture in colour once earned, and before that its outline
/// as a flat shape with its number. The pictures (`Badge1` … `Badge75` in Brand.xcassets) share
/// one canvas and stand on one line, so nine drawn at one size line up on a shelf.
struct JourneyBadgeArt: View {
    let milestone: Int
    let earned: Bool
    /// The side of the picture's square canvas.
    var size: CGFloat
    /// The flat shape's colour before the badge is earned, and its number's.
    var tint: Color = Brand.track
    var numberTint: Color = Brand.textSecondary
    /// Moves the badge so its body, not its canvas, is centred: for a step on the map.
    var centred = false
    /// The least size the number is drawn at (the brand's smallest text).
    var numberSize: CGFloat = 15

    /// The middle of each badge's body on its 448-pixel canvas (design/brand-art/README.md), and
    /// where its number reads best on the flat shape.
    private static let body: [Int: (centre: CGFloat, number: CGPoint)] = [
        1: (269, CGPoint(x: 224, y: 300)), 3: (278, CGPoint(x: 224, y: 310)), 7: (266, CGPoint(x: 224, y: 262)),
        14: (252, CGPoint(x: 224, y: 240)), 21: (271, CGPoint(x: 224, y: 310)), 30: (266, CGPoint(x: 224, y: 268)),
        45: (253, CGPoint(x: 224, y: 220)), 60: (254, CGPoint(x: 224, y: 290)), 75: (224, CGPoint(x: 206, y: 290)),
    ]

    var body: some View {
        let place = Self.body[milestone] ?? (224, CGPoint(x: 224, y: 224))
        let scale = size / 448
        ZStack {
            if earned {
                Image("Badge\(milestone)").resizable().interpolation(.high).scaledToFit()
            } else {
                Image("Badge\(milestone)").renderingMode(.template).resizable().interpolation(.high).scaledToFit()
                    .foregroundStyle(tint)
                Text("\(milestone)")
                    .font(.system(size: max(numberSize, size * 0.2), weight: .heavy)).monospacedDigit()
                    .foregroundStyle(numberTint)
                    .offset(x: (place.number.x - 224) * scale, y: (place.number.y - 224) * scale)
            }
        }
        .frame(width: size, height: size)
        .offset(y: centred ? (224 - place.centre) * scale : 0)
        .accessibilityHidden(true)
    }
}

// MARK: The Comeback badge

/// The outline of the Comeback badge on a 100-unit grid: a round glass body standing on two
/// boots, on the same base line as the nine pictures.
struct JourneyComebackShape: Shape {
    enum Part { case whole, body, boots }
    var part = Part.whole

    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / 100
        var path = Path()
        if part != .boots {
            path.addEllipse(in: CGRect(x: 15, y: 16, width: 70, height: 70))
        }
        if part != .body {
            for side in [CGFloat(-1), 1] {
                // The leg, then the foot pointing outward, with a rolled cuff on top.
                let leg = CGRect(x: 50 + side * 15 - 6.5, y: 78, width: 13, height: 15)
                path.addRoundedRect(in: leg, cornerSize: CGSize(width: 4, height: 4))
                let foot = CGRect(x: side < 0 ? 22.5 : 58.5, y: 86, width: 19, height: 10.5)
                path.addRoundedRect(in: foot, cornerSize: CGSize(width: 5, height: 5))
                path.addRoundedRect(in: leg.insetBy(dx: -2, dy: 0).divided(atDistance: 5, from: .minYEdge).slice,
                                    cornerSize: CGSize(width: 2.5, height: 2.5))
            }
        }
        return path.applying(CGAffineTransform(scaleX: unit, y: unit))
            .offsetBy(dx: rect.midX - 50 * unit, dy: rect.midY - 50 * unit)
    }
}

/// The water inside the Comeback badge: the lower part of the round body under one soft wave.
/// `surface` is only the wave itself, for the light along the water line.
private struct JourneyComebackWater: Shape {
    var surface = false

    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / 100
        var wave = Path()
        wave.move(to: CGPoint(x: 10, y: 50))
        wave.addCurve(to: CGPoint(x: 90, y: 49), control1: CGPoint(x: 36, y: 41), control2: CGPoint(x: 62, y: 58))
        if !surface {
            wave.addLine(to: CGPoint(x: 90, y: 90))
            wave.addLine(to: CGPoint(x: 10, y: 90))
            wave.closeSubpath()
            wave = wave.intersection(Path(ellipseIn: CGRect(x: 15, y: 16, width: 70, height: 70)))
        }
        return wave.applying(CGAffineTransform(scaleX: unit, y: unit))
            .offsetBy(dx: rect.midX - 50 * unit, dy: rect.midY - 50 * unit)
    }
}

/// The Comeback badge, drawn here because it has no picture: frosted glass with the brand's blue
/// water and red boots, like the nine, and a turn-back arrow where they carry a number. It is
/// lit from the upper left as they are, in tones mixed from the palette's own colours, and looks
/// the same in Light and Dark, as the pictures do.
struct JourneyComebackArt: View {
    let earned: Bool
    var size: CGFloat
    var tint: Color = Brand.track
    var numberTint: Color = Brand.textSecondary

    private static let ink = 0x101B34, cobalt = 0x123CF0, glacier = 0xAACDFF, vermilion = 0xED3827, pearl = 0xF8F9FC

    private static func tone(_ from: Int, _ to: Int, _ t: Double) -> Color {
        Color(uiColor: Brand.hex(JourneyTone.mix(from, to, t)))
    }

    var body: some View {
        ZStack {
            if earned {
                colour
            } else {
                JourneyComebackShape().fill(tint)
                arrow.foregroundStyle(numberTint)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var colour: some View {
        let unit = size / 100
        let light = UnitPoint(x: 0.36, y: 0.28)
        return ZStack {
            JourneyComebackShape(part: .boots)
                .fill(LinearGradient(colors: [Self.tone(Self.vermilion, Self.pearl, 0.22), Brand.Palette.vermilion,
                                              Self.tone(Self.vermilion, Self.ink, 0.3)],
                                     startPoint: UnitPoint(x: 0.5, y: 0.76), endPoint: UnitPoint(x: 0.5, y: 0.98)))
            // The glass: palest where the light lands, deepening to its lower rim.
            JourneyComebackShape(part: .body)
                .fill(RadialGradient(colors: [Brand.Palette.pearl, Self.tone(Self.glacier, Self.pearl, 0.45), Brand.Palette.glacier],
                                     center: light, startRadius: 0, endRadius: size * 0.46))
            JourneyComebackWater()
                .fill(LinearGradient(colors: [Self.tone(Self.cobalt, Self.glacier, 0.18), Brand.Palette.cobalt,
                                              Self.tone(Self.cobalt, Self.ink, 0.42)],
                                     startPoint: UnitPoint(x: 0.5, y: 0.44), endPoint: UnitPoint(x: 0.5, y: 0.88)))
            // The water is deeper towards the rim, as in a round jug.
            JourneyComebackWater()
                .fill(RadialGradient(colors: [.clear, Self.tone(Self.cobalt, Self.ink, 0.55).opacity(0.6)],
                                     center: UnitPoint(x: 0.44, y: 0.56), startRadius: size * 0.2, endRadius: size * 0.4))
            // Light along the water line and around the glass.
            JourneyComebackWater(surface: true)
                .stroke(Self.tone(Self.glacier, Self.pearl, 0.5).opacity(0.9), style: StrokeStyle(lineWidth: 2.4 * unit, lineCap: .round))
                .clipShape(JourneyComebackShape(part: .body))
            Circle().strokeBorder(Brand.Palette.pearl.opacity(0.75), lineWidth: 1.6 * unit)
                .frame(width: 70 * unit, height: 70 * unit)
                .offset(y: unit)
            Ellipse().fill(Brand.Palette.pearl.opacity(0.85))
                .frame(width: 21 * unit, height: 10 * unit)
                .rotationEffect(.degrees(-34))
                .offset(x: -15 * unit, y: -21 * unit)
            Circle().fill(Brand.Palette.pearl.opacity(0.8))
                .frame(width: 4.5 * unit, height: 4.5 * unit)
                .offset(x: -26 * unit, y: -9 * unit)
            arrow.foregroundStyle(Brand.Palette.pearl)
                .shadow(color: Self.tone(Self.cobalt, Self.ink, 0.6).opacity(0.7), radius: 0.6 * unit, x: 0, y: 1.6 * unit)
        }
    }

    private var arrow: some View {
        Image(systemName: "arrow.uturn.up").font(.system(size: size * 0.3, weight: .heavy))
            .offset(y: size * 0.03)
    }
}

// MARK: The shelf

/// Which badge is shown large.
enum JourneyBadgeChoice: Identifiable, Equatable {
    case streak(Int)
    case comeback

    var id: String {
        switch self {
        case .streak(let milestone): "\(milestone)"
        case .comeback: "comeback"
        }
    }
}

/// The nine streak badges in a grid: the earned ones in colour with the day and date, the others
/// as flat shapes with what they need, and the next one marked with the days left. The Comeback
/// badge joins them once a day has been missed. Tapping one shows it large.
struct JourneyBadgeShelf: View {
    let progress: Challenge.Progress
    let dates: ChallengeDates
    let open: (JourneyBadgeChoice) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let _ = noteUpdate("JourneyBadgeShelf")
        VStack(alignment: .leading, spacing: 16) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { title; Spacer(minLength: 8); count }
                VStack(alignment: .leading, spacing: 2) { title; count }
            }
            if typeSize.isAccessibilitySize {
                VStack(spacing: 0) {
                    ForEach(choices) { choice in
                        SectionSeparator()
                        cell(choice, wide: true)
                    }
                    SectionSeparator()
                }
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 3), spacing: 20) {
                    ForEach(choices) { cell($0, wide: false) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: some View {
        Text("Badges").brandText(.title2).foregroundStyle(Brand.text).accessibilityAddTraits(.isHeader)
    }

    private var count: some View {
        Text(JourneyWords.badgeCount(progress)).brandText(.footnote).foregroundStyle(Brand.textSecondary)
            .accessibilityIdentifier("journey-badge-count")
    }

    private var choices: [JourneyBadgeChoice] {
        Challenge.Progress.milestones.map(JourneyBadgeChoice.streak) + (progress.comeback == .unavailable ? [] : [.comeback])
    }

    private func cell(_ choice: JourneyBadgeChoice, wide: Bool) -> some View {
        let facts = JourneyBadgeFacts(choice, progress: progress, dates: dates)
        return Button { open(choice) } label: {
            Group {
                if wide {
                    HStack(spacing: 16) {
                        JourneyBadgePicture(choice: choice, facts: facts, size: 96)
                        VStack(alignment: .leading, spacing: 4) { words(facts, centred: false) }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 12)
                } else {
                    VStack(spacing: 6) {
                        JourneyBadgePicture(choice: choice, facts: facts, size: 104)
                        words(facts, centred: true)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(QuietButtonStyle())
        .accessibilityLabel(facts.spoken)
        .accessibilityHint("Shows the badge large")
        .accessibilityIdentifier("journey-badge-\(choice.id)")
    }

    @ViewBuilder private func words(_ facts: JourneyBadgeFacts, centred: Bool) -> some View {
        Text(facts.name).brandText(.label).foregroundStyle(Brand.text)
            .multilineTextAlignment(centred ? .center : .leading)
            .fixedSize(horizontal: false, vertical: true)
        if facts.state == .next {
            // A chip never wraps, and at the largest text sizes it is wider than the screen, which
            // pushed the whole of Journey past both edges. The same words then wrap on the same ground.
            ViewThatFits(in: .horizontal) {
                Chip(text: facts.caption, tone: .accent)
                Text(facts.caption).brandText(.label).foregroundStyle(Brand.onAccent)
                    .multilineTextAlignment(centred ? .center : .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Brand.accent))
            }
        } else {
            Text(facts.caption).brandText(.footnote).foregroundStyle(Brand.textSecondary)
                .multilineTextAlignment(centred ? .center : .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// What the shelf and the large view say about one badge.
struct JourneyBadgeFacts {
    enum State { case earned, next, waiting }

    let state: State
    /// "14 days", "Comeback".
    let name: String
    /// "Day 14 · 11 Oct", "3 days to go", "in a row".
    let caption: String
    let title: String
    let sentence: String
    let spoken: String

    init(_ choice: JourneyBadgeChoice, progress: Challenge.Progress, dates: ChallengeDates) {
        switch choice {
        case .streak(let milestone):
            name = JourneyWords.days(milestone)
            title = JourneyWords.badgeTitle(milestone)
            sentence = JourneyWords.badgeSentence(milestone, in: progress, dates: dates)
            spoken = JourneyWords.badgeLabel(milestone, in: progress, dates: dates)
            if let badge = progress.badges.first(where: { $0.milestone == milestone }) {
                state = .earned
                caption = "Day \(badge.day) · \(dates.label(badge.date, format: "d MMM"))"
            } else if let next = progress.nextBadge, next.milestone == milestone {
                state = .next
                caption = "\(JourneyWords.days(next.daysLeft)) to go"
            } else {
                state = .waiting
                caption = milestone == 1 ? "finished" : "in a row"
            }
        case .comeback:
            name = "Comeback"
            title = JourneyWords.comebackTitle
            sentence = JourneyWords.comebackSentence(progress.comeback, dates: dates)
            spoken = JourneyWords.comebackLabel(progress.comeback, dates: dates) ?? JourneyWords.comebackTitle
            switch progress.comeback {
            case .earned(let day, let date):
                state = .earned
                caption = "Day \(day) · \(dates.label(date, format: "d MMM"))"
            case .open(let daysLeft):
                state = .next
                caption = "\(JourneyWords.days(daysLeft)) to go"
            case .unavailable:
                state = .waiting
                caption = "after a missed day"
            }
        }
    }
}

/// A badge's picture in the state the facts give: colour, the marked next one, or a quiet shape.
struct JourneyBadgePicture: View {
    let choice: JourneyBadgeChoice
    let facts: JourneyBadgeFacts
    var size: CGFloat

    var body: some View {
        let tint = facts.state == .next ? Brand.accentSoft : Brand.track
        let numberTint = facts.state == .next ? Brand.onAccentSoft : Brand.textSecondary
        switch choice {
        case .streak(let milestone):
            JourneyBadgeArt(milestone: milestone, earned: facts.state == .earned, size: size, tint: tint, numberTint: numberTint)
        case .comeback:
            JourneyComebackArt(earned: facts.state == .earned, size: size, tint: tint, numberTint: numberTint)
        }
    }
}

/// One badge shown large with one sentence.
struct JourneyBadgeDetail: View {
    let choice: JourneyBadgeChoice
    let progress: Challenge.Progress
    let dates: ChallengeDates
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let facts = JourneyBadgeFacts(choice, progress: progress, dates: dates)
        ScrollView {
            VStack(spacing: 14) {
                JourneyBadgePicture(choice: choice, facts: facts, size: 220)
                    .padding(.top, 28)
                Text(facts.title).brandText(.title).foregroundStyle(Brand.text)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("journey-badge-title")
                Text(facts.sentence).brandText(.body).foregroundStyle(Brand.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("journey-badge-sentence")
                Button("Done") { dismiss() }
                    .buttonStyle(SecondaryPillStyle(expands: false))
                    .padding(.top, 10)
                    .accessibilityIdentifier("journey-badge-done")
            }
            .padding(.horizontal, Brand.Metric.margin)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Brand.ground.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .brandSheet()
    }
}

/// Compared by what it shows; its buttons do the same thing however often they are made again.
extension JourneyBadgeShelf: Equatable {
    nonisolated static func == (old: JourneyBadgeShelf, new: JourneyBadgeShelf) -> Bool {
        old.progress == new.progress && old.dates.calendar == new.dates.calendar
    }
}
