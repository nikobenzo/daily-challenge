import ChallengeCore
import SwiftUI

/// "Day is done": the full-screen celebration when the last of the five goals closes. The
/// headline, the live jug large in its cheer or jump with five drops arcing over it and a few
/// ribbons of confetti, the streak in the accent colour, and the next badge. On a day a badge was
/// earned the badge is the star. A button, a tap anywhere and VoiceOver's escape all close it.
///
/// With Reduce Motion it is the settled picture: the jug stands with happy eyes, the ribbons lie
/// where they would come to rest, the drops hang in their arc and the streak is already counted.
struct DayDoneScreen: View {
    let model: DayDoneModel
    /// Seconds into the celebration to hold it at, for a capture. Nil: it plays.
    var heldAt: Double?
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.trackerReduceMotionOverride) private var reduceMotionOverride
    @State private var began: Date?
    @State private var cue: JugCue?
    @State private var counted = false
    /// Everything has come to rest: the timeline has nothing more to draw.
    @State private var settled = false
    @State private var shown = false
    @State private var leaving = false
    /// A tap closes only after a moment, so the tap that finished the day cannot also close this.
    @State private var takesTaps = false
    @State private var jugFrame = CGRect.zero
    @State private var countPoint = CGPoint.zero
    @AccessibilityFocusState private var headlineFocused: Bool
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }

    private nonisolated static let space = "dayDone"

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { screen in
                ScrollView {
                    content
                        .padding(.horizontal, Brand.Metric.margin)
                        .padding(.top, 12)
                        .frame(minHeight: screen.size.height)
                        // The canvas and both landing points share the same origin, even on
                        // phones with a sensor housing or when the larger type scrolls.
                        .overlay { confetti }
                        .coordinateSpace(.named(Self.space))
                        .contentShape(Rectangle())
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            Button("Done") { dismiss() }
                .buttonStyle(PrimaryPillStyle())
                .padding(.horizontal, Brand.Metric.margin)
                .padding(.vertical, 12)
                .accessibilityIdentifier("day-done-close")
        }
        #if DEBUG
        .frame(maxWidth: PhoneFixtures.todayWidth)
        #endif
        .frame(maxWidth: .infinity)
        .background(Brand.ground.ignoresSafeArea())
        .opacity(shown && !leaving ? 1 : 0)
        .contentShape(Rectangle())
        .onTapGesture { if takesTaps { dismiss() } }
        .accessibilityAction(.escape) { dismiss() }
        .sensoryFeedback(.impact(weight: .medium), trigger: counted) { _, counted in counted && heldAt == nil }
        .presentationBackground(.clear)
        .task { await play() }
    }

    // MARK: Layout

    private var content: some View {
        VStack(spacing: 0) {
            headline
            // The jug takes the room that is left; the top of it is headroom for its jump.
            GeometryReader { area in
                let height = min(model.earnedBadge == nil ? 350 : 260, area.size.height * 0.8,
                                 area.size.width * JugCharacterView.slot.height / JugCharacterView.slot.width)
                JugCharacterView(millilitres: 4_000, goal: 4_000, height: max(120, height), cue: cue, expression: .happy,
                                 wavesOnTap: false, reactsToWater: false)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { jugFrame = $0 }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 235)
            if model.earnedBadge != nil { star } else { streak }
            next.padding(.top, 6)
        }
    }

    private var headline: some View {
        VStack(spacing: -6) {
            HStack(spacing: 8) {
                Text(model.headline).monospacedDigit()
                if model.isLastDay, model.earnedBadge != Challenge.Progress.length {
                    // The calendar ran for 75 days, but the streak badge has not been earned.
                    Image("Badge75").resizable().scaledToFit().frame(width: 64, height: 64)
                        .saturation(0).opacity(0.65)
                }
            }
            Text(model.ending.line)
        }
        .brandText(.hero)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .foregroundStyle(Brand.text)
        .multilineTextAlignment(.center)
        .lineLimit(1).minimumScaleFactor(0.35)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.spoken)
        .accessibilityAddTraits(.isHeader)
        .accessibilityFocused($headlineFocused)
        .accessibilityIdentifier("day-done-headline")
    }

    /// "12-day streak" in the accent colour. It shows yesterday's count until the drops land in it.
    private var streak: some View {
        let count = counted ? model.streak : model.streakBefore
        return Text("\(count)-day streak")
            .brandText(.hero).monospacedDigit()
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .foregroundStyle(Brand.accent)
            .lineLimit(1).minimumScaleFactor(0.4)
            .contentTransition(reduceMotion ? .identity : .numericText(value: Double(count)))
            .scaleEffect(counted && !reduceMotion ? 1 : 0.96)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGPoint.self) { proxy in
                let frame = proxy.frame(in: .named(Self.space))
                return CGPoint(x: frame.minX + frame.width * 0.14, y: frame.midY)
            } action: { countPoint = $0 }
            .padding(.top, 6)
            .accessibilityLabel(model.streakLine)
            .accessibilityIdentifier("day-done-streak")
    }

    /// A badge earned today is the star: its picture large, "Your 14-day badge", then the streak.
    private var star: some View {
        VStack(spacing: 4) {
            Image("Badge\(model.earnedBadge ?? 1)").resizable().interpolation(.high).scaledToFit()
                .frame(height: model.isLastDay ? 150 : 124)
                .scaleEffect(counted || reduceMotion ? 1 : 0.4)
                .opacity(counted || reduceMotion ? 1 : 0)
                .onGeometryChange(for: CGPoint.self) { proxy in
                    let frame = proxy.frame(in: .named(Self.space))
                    return CGPoint(x: frame.midX, y: frame.midY)
                } action: { countPoint = $0 }
                .accessibilityHidden(true)
            Text(model.earnedLine ?? "").brandText(.display).foregroundStyle(Brand.accent)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("day-done-earned")
            Text([model.streakLine, model.lastDayLine].compactMap { $0 }.joined(separator: " · "))
                .brandText(.bodyStrong).foregroundStyle(Brand.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("day-done-streak")
        }
        .frame(maxWidth: .infinity)
    }

    /// The next badge with its picture; beside a badge just earned it is a quieter line.
    @ViewBuilder private var next: some View {
        if model.earnedBadge != nil {
            Text(model.nextLine).brandText(.body).foregroundStyle(Brand.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("day-done-next")
        } else {
            HStack(spacing: 8) {
                Image(model.nextBadgePicture).resizable().interpolation(.high).scaledToFit()
                    .frame(width: 96, height: 96)
                    .accessibilityHidden(true)
                Text([model.lastDayLine, model.nextLine].compactMap { $0 }.joined(separator: " ")
                    .replacingOccurrences(of: "-day badge", with: "‑day badge"))
                    .brandText(.title2).fontWeight(.heavy).foregroundStyle(Brand.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel([model.lastDayLine, model.nextLine].compactMap { $0 }.joined(separator: " "))
                    .accessibilityIdentifier("day-done-next")
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: Confetti and drops

    @ViewBuilder private var confetti: some View {
        let ending = model.ending
        let pieces = model.isLastDay ? 14 : 5 + model.endingIndex % 3
        if reduceMotion {
            DayDoneConfetti(confetti: ending.confetti, drops: ending.drops, pieces: pieces, seed: model.day, jug: jugFrame,
                            target: countPoint, time: nil)
        } else if let heldAt {
            DayDoneConfetti(confetti: ending.confetti, drops: ending.drops, pieces: pieces, seed: model.day, jug: jugFrame,
                            target: countPoint, time: heldAt)
        } else if let began {
            TimelineView(.animation(paused: settled)) { timeline in
                DayDoneConfetti(confetti: ending.confetti, drops: ending.drops, pieces: pieces, seed: model.day, jug: jugFrame,
                                target: countPoint, time: min(DayDoneConfetti.length, timeline.date.timeIntervalSince(began)))
            }
        }
    }

    // MARK: Playing and closing

    private func play() async {
        let ending = model.ending
        headlineFocused = true
        if reduceMotion || heldAt != nil {
            // The settled picture, or one held moment of it.
            counted = reduceMotion || (heldAt ?? 0) >= DayDoneConfetti.dropsLand
            shown = true
            takesTaps = true
            return
        }
        began = Date()
        cue = JugCue(ending.move, then: ending.then)
        withAnimation(.easeOut(duration: 0.22)) { shown = true }
        do {
            try await Task.sleep(for: .milliseconds(700))
            takesTaps = true
            try await Task.sleep(for: .milliseconds(Int(DayDoneConfetti.dropsLand * 1_000) - 700))
            withAnimation(.spring(response: 0.32, dampingFraction: 0.55)) { counted = true }
            try await Task.sleep(for: .seconds(DayDoneConfetti.length - DayDoneConfetti.dropsLand + 0.1))
            settled = true
        } catch {}
    }

    private func dismiss() {
        guard !leaving else { return }
        guard !reduceMotion else { close(); return }
        withAnimation(.easeIn(duration: 0.18)) { leaving = true }
        Task {
            try? await Task.sleep(for: .milliseconds(180))
            close()
        }
    }
}
