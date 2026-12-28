import ChallengeCore
import SwiftUI

// The picture in the middle of each scene, and what one scene hands to the next.
//
// The things that are handed over (the jug, the drop, the five rings, the curve) are drawn once,
// by `WelcomeActors`, on top of the scene. Each scene's stage only lays out invisible slots that
// say where they stand in it. An actor follows the slot of the scene that is showing with
// `matchedGeometryEffect`, so when the scene changes inside an animation it travels to its new
// place: the drop into the jug, the jug into the first ring, the rings onto the arc, the arc
// into the path. With Reduce Motion the whole scene is replaced by a cross-fade instead
// (`WelcomeView`), and nothing travels.

/// Something one scene hands to the next.
enum WelcomeActor: Hashable {
    case jug, drop, ring(Int), trail
}

/// An actor's place in one scene.
struct WelcomeSlot: Hashable {
    let scene: Int
    let actor: WelcomeActor
}

extension View {
    /// Marks this view's frame as `actor`'s place in `scene`.
    func welcomeSlot(_ actor: WelcomeActor, scene: Int, in space: Namespace.ID) -> some View {
        matchedGeometryEffect(id: WelcomeSlot(scene: scene, actor: actor), in: space, properties: .frame,
                              anchor: .center, isSource: true)
    }

    /// Draws this view in `actor`'s place in `scene`.
    func welcomeFollows(_ actor: WelcomeActor, scene: Int, in space: Namespace.ID) -> some View {
        matchedGeometryEffect(id: WelcomeSlot(scene: scene, actor: actor), in: space, properties: .frame,
                              anchor: .center, isSource: false)
    }
}

/// What the scenes draw from: the welcome's own draft, or the real day on the last scene.
struct WelcomeContent: Equatable {
    var millilitres: Int
    var targets: Challenge.Targets
    var hours: WelcomeHours

    var waterProgress: Double {
        targets.water.goal > 0 ? min(1, Double(millilitres) / Double(targets.water.goal)) : 0
    }

    /// Water, then the four slots in the challenge's order.
    static let slots: [Challenge.TargetSlot?] = [nil, .workout, .walk, .diet, .bibleReading]

    func pictogram(_ ring: Int) -> GoalPictogram {
        guard let slot = Self.slots[ring] else { return .drop }
        return GoalWords.pictogram(slot, targets[slot])
    }

    func name(_ ring: Int) -> String {
        guard let slot = Self.slots[ring] else { return "Water" }
        return targets[slot].name
    }

    /// The ring as VoiceOver reads it: "Yoga, 30 minutes".
    func spoken(_ ring: Int) -> String {
        guard let slot = Self.slots[ring] else {
            return "Water, \(targets.water.goal.formatted()) millilitres a day"
        }
        return GoalWords.spoken(slot, targets[slot])
    }
}

// MARK: Actors

/// The curve of scenes 4 and 5, drawn behind the scene so the badges stand on it.
struct WelcomeTrailActor: View {
    let scene: Int
    let space: Namespace.ID

    var body: some View {
        WelcomeTrailShape(unrolled: scene >= 5 ? 1 : 0)
            .stroke(Brand.accentSoft, style: StrokeStyle(lineWidth: scene >= 5 ? 9 : 4, lineCap: .round, lineJoin: .round))
            .welcomeFollows(.trail, scene: scene, in: space)
            .opacity(scene == 4 || scene == 5 ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The jug, the drop and the five rings, each in its place in the scene showing.
struct WelcomeActors: View {
    let scene: Int
    let content: WelcomeContent
    /// The ring whose alternatives show in scene 3.
    let focus: Int
    /// False until scene 1's drop has fallen into view.
    let dropFallen: Bool
    /// What the jug does on the last scene: a cheer for a challenge that began, a wave otherwise.
    let ending: JugMove
    let space: Namespace.ID
    @State private var cue: JugCue?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The scene that showed before this one.
    @State private var arrivedFrom: Int?

    var body: some View {
        ZStack {
            ForEach(0..<5, id: \.self) { ring in
                WelcomeRing(pictogram: content.pictogram(ring), progress: ring == 0 ? content.waterProgress : nil,
                            selected: scene == 3 && focus == ring)
                    .welcomeFollows(.ring(ring), scene: scene, in: space)
                    .opacity(scene == 3 || scene == 4 || scene == 6 ? 1 : 0)
            }
            // Hello's low waterline is an illustration. Only the taps on scene 2 count.
            WelcomeJug(millilitres: scene == 1 ? max(1_800, content.millilitres) : content.millilitres,
                       goal: content.targets.water.goal,
                       mood: scene == 1 ? .watching : scene == 6 ? .proud : .pouring, cue: cue,
                       dropFallen: dropFallen,
                       showing: scene <= 2 || scene == 6)
                .rotationEffect(.degrees(scene == 1 && dropFallen && !reduceMotion ? 5 : 0))
                .welcomeFollows(.jug, scene: scene, in: space)
                .opacity(scene <= 2 || scene == 6 ? 1 : 0)
            WelcomeDrop()
                .welcomeFollows(.drop, scene: scene, in: space)
                .opacity(scene == 1 && dropFallen ? 1 : 0)
                .offset(x: dropFallen ? 0 : -80, y: dropFallen ? 0 : -150)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: scene) {
            let from = arrivedFrom
            arrivedFrom = scene
            if scene == 6 {
                cue = JugCue(ending)
            } else if scene == 2, from == 1 {
                // The drop of scene 1 lands in the jug.
                try? await Task.sleep(for: .milliseconds(330))
                if !Task.isCancelled { cue = JugCue(.bounce) }
            }
        }
    }
}

/// One of the five as a ring with its pictogram inside. Water's ring fills with the day's water.
struct WelcomeRing: View {
    let pictogram: GoalPictogram
    var progress: Double?
    var selected = false

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let line = max(1.5, side * 0.09)
            ZStack {
                Circle().stroke(selected ? Brand.accent : Brand.track, lineWidth: line)
                if let progress, progress > 0, !selected {
                    Circle().trim(from: 0, to: max(0.001, progress))
                        .stroke(Brand.accent, style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                PictogramView(pictogram, size: side * 0.44)
                    .foregroundStyle(pictogram == .drop ? Brand.accent : Brand.text)
                    // Too small to read as a picture once the ring is a dot.
                    .opacity(side < 26 ? 0 : 1)
            }
            .padding(line / 2)
            .frame(width: side, height: side)
            .scaleEffect(selected ? 1.07 : 1)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}

// MARK: Stages

/// The slots and the scene's own scenery, for the scene showing.
struct WelcomeStage: View {
    let scene: Int
    let content: WelcomeContent
    @Binding var focus: Int
    let space: Namespace.ID

    var body: some View {
        switch scene {
        case 1: WelcomeJugStage(scene: 1, space: space, tall: true)
        case 2: WelcomeJugStage(scene: 2, space: space, tall: false)
        case 3: WelcomeFiveStage(content: content, focus: $focus, space: space)
        case 4: WelcomeDayStage(content: content, space: space)
        case 5: WelcomePathStage(space: space)
        default: WelcomeBegunStage(content: content, space: space)
        }
    }
}

/// Scenes 1 and 2: the jug in the middle. In scene 1 the drop hangs in the air above its lip;
/// in scene 2 the drop's place is inside the jug, where it lands and is gone.
private struct WelcomeJugStage: View {
    let scene: Int
    let space: Namespace.ID
    let tall: Bool

    var body: some View {
        GeometryReader { proxy in
            let room = proxy.size.height - (tall ? 78 : 34)
            let height = max(120, min(room, proxy.size.width * (tall ? 0.98 : 0.72)))
            let width = height * WelcomeJug.aspect
            let centre = CGPoint(x: proxy.size.width / 2, y: proxy.size.height - height / 2 - 22)
            ZStack {
                Color.clear.frame(width: width, height: height)
                    .welcomeSlot(.jug, scene: scene, in: space)
                    .position(centre)
                // The drop hangs in the air over the jug's mouth, and lands inside it.
                Color.clear.frame(width: tall ? width * 0.1 : 8, height: tall ? width * 0.14 : 12)
                    .welcomeSlot(.drop, scene: scene, in: space)
                    .position(x: centre.x + width * (WelcomeJug.mouth - 0.5),
                              y: tall ? centre.y - height / 2 - width * 0.12 : centre.y + height * 0.1)
                // Everything that appears later starts from the jug.
                ForEach(0..<5, id: \.self) { ring in
                    Color.clear.frame(width: 18, height: 18)
                        .welcomeSlot(.ring(ring), scene: scene, in: space)
                        .position(x: centre.x, y: centre.y + height * 0.12)
                }
                Color.clear.frame(width: width, height: height * 0.5)
                    .welcomeSlot(.trail, scene: scene, in: space)
                    .position(centre)
            }
        }
        .frame(minHeight: tall ? 250 : 190)
    }
}

/// Scene 3: the five rings, three over two, each with its name. A ring is a button: the chosen
/// one's alternatives show in the panel below.
private struct WelcomeFiveStage: View {
    let content: WelcomeContent
    @Binding var focus: Int
    let space: Namespace.ID
    @ScaledMetric(relativeTo: .subheadline) private var ringSide = 72.0

    var body: some View {
        WelcomeFiveLayout(spacing: 14) {
            ForEach(0..<5, id: \.self, content: cell)
        }
        .background {
            Color.clear.welcomeSlot(.trail, scene: 3, in: space)
        }
        .frame(maxHeight: .infinity)
        .padding(.vertical, 8)
    }

    private func cell(_ ring: Int) -> some View {
        let side = min(ringSide, 96)
        return Button { focus = ring } label: {
            VStack(spacing: 6) {
                Color.clear.frame(width: side, height: side)
                    .welcomeSlot(.ring(ring), scene: 3, in: space)
                    .overlay {
                        if ring == 0 {
                            // The jug of scene 2 shrinks into the water ring, and the drop with it.
                            Color.clear.frame(width: side * 0.5, height: side * 0.5 / WelcomeJug.aspect)
                                .welcomeSlot(.jug, scene: 3, in: space)
                            Color.clear.frame(width: 6, height: 8)
                                .welcomeSlot(.drop, scene: 3, in: space)
                        }
                    }
                Text(content.name(ring))
                    .brandText(focus == ring ? .label : .footnote)
                    .foregroundStyle(focus == ring ? Brand.text : Brand.textSecondary)
                    .lineLimit(2).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(QuietButtonStyle())
        .accessibilityLabel(content.spoken(ring))
        .accessibilityHint(ring == 0 ? "Water is always one of the five" : "Shows other choices for this goal")
        .accessibilityAddTraits(focus == ring ? .isSelected : [])
        .accessibilityIdentifier("welcome-ring-\(ring)")
    }
}

/// Five cells as three over two: each a third of the width, the lower two centred under the
/// gaps of the upper three.
private struct WelcomeFiveLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        let heights = rowHeights(subviews, cell: width / 3)
        return CGSize(width: width, height: heights.0 + spacing + heights.1)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cell = bounds.width / 3
        let heights = rowHeights(subviews, cell: cell)
        for (index, subview) in subviews.enumerated() {
            let upper = index < 3
            let x = bounds.minX + (upper ? CGFloat(index) * cell : cell / 2 + CGFloat(index - 3) * cell)
            let y = upper ? bounds.minY : bounds.minY + heights.0 + spacing
            subview.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: cell, height: nil))
        }
    }

    private func rowHeights(_ subviews: Subviews, cell: CGFloat) -> (CGFloat, CGFloat) {
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: cell, height: nil)).height }
        return (heights.prefix(3).max() ?? 0, heights.dropFirst(3).max() ?? 0)
    }
}

/// Scene 4: the five on the arc of the day, over a horizon marked with the hours chosen.
private struct WelcomeDayStage: View {
    let content: WelcomeContent
    let space: Namespace.ID

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { proxy in
                let rect = CGRect(origin: .zero, size: proxy.size)
                ZStack {
                    Color.clear.frame(width: rect.width, height: rect.height)
                        .welcomeSlot(.trail, scene: 4, in: space)
                        .position(x: rect.midX, y: rect.midY)
                    ForEach(0..<5, id: \.self) { ring in
                        let point = WelcomeTrail.arc(WelcomeTrail.ringPositions[ring])
                        Circle().fill(WelcomeLook.ground(4)).frame(width: 52, height: 52)
                            .welcomeSlot(.ring(ring), scene: 4, in: space)
                            .position(x: rect.minX + point.x * rect.width, y: rect.minY + point.y * rect.height)
                    }
                    Color.clear.frame(width: 10, height: 10)
                        .welcomeSlot(.jug, scene: 4, in: space)
                        .position(x: rect.minX + WelcomeTrail.arc(WelcomeTrail.ringPositions[0]).x * rect.width,
                                  y: rect.minY + WelcomeTrail.arc(WelcomeTrail.ringPositions[0]).y * rect.height)
                }
            }
            .frame(minHeight: 150, maxHeight: 210)
            .padding(.horizontal, 6)
            Brand.separator.frame(height: Brand.Metric.stroke)
            HStack {
                Text(WelcomeWords.time(content.hours.startMinute))
                Spacer(minLength: 8)
                Text(WelcomeWords.time(content.hours.endMinute))
            }
            .brandText(.label).monospacedDigit()
            .foregroundStyle(Brand.textSecondary)
        }
        .frame(maxHeight: .infinity)
    }
}

/// Scene 5: the nine milestones along the winding path. Step 1 is lit; the rest are still to earn.
private struct WelcomePathStage: View {
    let space: Namespace.ID

    var body: some View {
        GeometryReader { proxy in
            let rect = CGRect(origin: .zero, size: proxy.size)
            let badge = min(74, rect.width * 0.2, rect.height * 0.26)
            ZStack {
                Color.clear.frame(width: rect.width, height: rect.height)
                    .welcomeSlot(.trail, scene: 5, in: space)
                    .position(x: rect.midX, y: rect.midY)
                ForEach(Array(WelcomeTrail.milestones.enumerated()), id: \.element) { index, milestone in
                    let stop = WelcomeTrail.stops[index]
                    WelcomeBadge(milestone: milestone, lit: index == 0)
                        .frame(width: badge, height: badge)
                        .background(Circle().fill(WelcomeLook.ground(5)))
                        .position(x: rect.minX + stop.x * rect.width, y: rect.minY + stop.y * rect.height)
                }
                // The five rings of scene 4 land on step 1.
                let start = WelcomeTrail.stops[0]
                ForEach(0..<5, id: \.self) { ring in
                    Color.clear.frame(width: 8, height: 8)
                        .welcomeSlot(.ring(ring), scene: 5, in: space)
                        .position(x: rect.minX + start.x * rect.width, y: rect.minY + start.y * rect.height)
                }
                Color.clear.frame(width: 8, height: 8)
                    .welcomeSlot(.jug, scene: 5, in: space)
                    .position(x: rect.minX + start.x * rect.width, y: rect.minY + start.y * rect.height)
            }
        }
        .frame(minHeight: 230, maxHeight: 330)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("A winding path with nine badges, for streaks of 1, 3, 7, 14, 21, 30, 45, 60 and 75 days. "
                            + "You are at the start, on day 1.")
        .accessibilityIdentifier("welcome-path")
    }
}

/// A milestone's badge picture. One that is not earned yet is drawn pale and without colour.
struct WelcomeBadge: View {
    let milestone: Int
    let lit: Bool

    var body: some View {
        Image("Badge\(milestone)")
            .resizable().interpolation(.high).scaledToFit()
            .saturation(lit ? 1 : 0.25)
            .opacity(lit ? 1 : 0.5)
            .scaleEffect(lit ? 1.16 : 1)
            .accessibilityHidden(true)
    }
}

/// Scene 6: the jug with today's real water, and the five under it.
private struct WelcomeBegunStage: View {
    let content: WelcomeContent
    let space: Namespace.ID

    var body: some View {
        GeometryReader { proxy in
            let rings: CGFloat = 46
            let height = max(110, min(proxy.size.height - rings - 74, proxy.size.width * 0.66))
            let width = height * WelcomeJug.aspect
            let centre = CGPoint(x: proxy.size.width / 2, y: (proxy.size.height - rings - 34) - height / 2)
            ZStack {
                Color.clear.frame(width: width, height: height)
                    .welcomeSlot(.jug, scene: 6, in: space)
                    .position(centre)
                HStack(spacing: 14) {
                    ForEach(0..<5, id: \.self) { ring in
                        Color.clear.frame(width: rings, height: rings)
                            .welcomeSlot(.ring(ring), scene: 6, in: space)
                    }
                }
                .position(x: proxy.size.width / 2, y: proxy.size.height - rings / 2 - 4)
                // The path folds away into the jug.
                Color.clear.frame(width: width * 0.4, height: height * 0.3)
                    .welcomeSlot(.trail, scene: 6, in: space)
                    .position(centre)
            }
        }
        .frame(minHeight: 200)
    }
}
