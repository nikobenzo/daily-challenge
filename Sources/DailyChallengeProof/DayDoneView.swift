import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// The day is done: the scene that takes over Today when the fifth goal is met. The day's
/// number, the jug cheering once, the streak, and the badge just earned or the next one.
/// "Done" returns to Today; closing the popup or changing tab does too.
struct DayDoneScene: View {
    let progress: Challenge.Progress
    let milestone: Bool
    let done: () -> Void
    @Environment(\.trackerReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var thrown = false

    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    /// The badge earned by finishing today, if any.
    private var earned: Challenge.Progress.Badge? { progress.badges.last { $0.day == progress.day } }

    var body: some View {
        VStack(spacing: 0) {
            Text(milestone ? "75 days\nin a row" : "Day \(progress.day)\nis complete")
                .font(.system(size: 38, weight: .heavy)).tracking(-1.1)
                .multilineTextAlignment(.center).lineSpacing(-4)
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            // Full: the day's water is in it.
            JugActor(millilitres: Challenge.Targets.standard.water.goal, height: 216, pose: .cheer)
                .padding(.top, 10)
                .accessibilityHidden(true)
            Text(ProgressWords.streak(progress.currentStreak))
                .font(Theme.Fonts.hero).tracking(Theme.Tracking.hero)
                .foregroundStyle(Theme.accent)
                .padding(.top, 10)
            badge.padding(.top, 10)
            Button("Done", action: done)
                .buttonStyle(KeyStyle.primary(height: Theme.Size.largePill, font: Theme.Fonts.appName))
                .keyboardShortcut(.defaultAction)
                .padding(.top, 24)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 26)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                Theme.ground
                confetti
            }
        }
        .onAppear {
            guard !reduceMotion else { thrown = true; return }
            withAnimation(Theme.Motion.fly.delay(0.05)) { thrown = true }
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var badge: some View {
        if let earned {
            row(milestone: earned.milestone, earned: true, text: "You earned your \(ProgressWords.badgeTitle(earned.milestone))")
        } else if let next = progress.nextBadge {
            row(milestone: next.milestone, earned: false, text: ProgressWords.nextBadge(next))
        }
    }

    private func row(milestone: Int, earned: Bool, text: String) -> some View {
        HStack(spacing: 10) {
            BadgePicture(milestone: milestone, earned: earned).frame(width: 46, height: 46)
            Text(text).font(Theme.Fonts.link).foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// Six flat pieces in the brand's colours, thrown out from behind the jug once.
    private var confetti: some View {
        GeometryReader { proxy in
            let centre = CGPoint(x: proxy.size.width / 2, y: proxy.size.height * 0.44)
            ForEach(Array(Self.pieces.enumerated()), id: \.offset) { _, piece in
                Capsule(style: .circular).fill(piece.color)
                    .frame(width: piece.width, height: 10)
                    .rotationEffect(.degrees(piece.angle))
                    .position(thrown ? CGPoint(x: centre.x + piece.x * proxy.size.width, y: centre.y + piece.y) : centre)
                    .opacity(thrown ? 1 : 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private struct Piece { let x: CGFloat, y: CGFloat, angle: Double, width: CGFloat, color: Color }
    private static let pieces = [
        Piece(x: -0.39, y: -70, angle: -40, width: 22, color: Theme.flame),
        Piece(x: 0.38, y: -52, angle: 28, width: 22, color: Theme.soft),
        Piece(x: -0.42, y: 22, angle: 64, width: 14, color: Theme.accent),
        Piece(x: 0.42, y: 20, angle: -58, width: 14, color: Theme.accent),
        Piece(x: -0.34, y: 100, angle: 18, width: 22, color: Theme.soft),
        Piece(x: 0.35, y: 84, angle: -24, width: 22, color: Theme.flame),
    ]
}

/// The steps from the fifth goal to the scene: the stop swells, tucks away, a beat, and the
/// scene wipes up over Today. With Reduce Motion the scene is simply there.
@MainActor @Observable
final class DayDonePresenter {
    /// Which of the five was pressed last: the stop that swells.
    enum Goal: Hashable { case water, slot(Challenge.TargetSlot) }

    var lastPressed: Goal?
    /// The pressed stop's size while it swells and tucks: 1 at rest.
    private(set) var stopScale: CGFloat = 1
    /// How much of the scene has wiped in, 0...1; nil when it is not shown.
    private(set) var wipe: CGFloat?
    private(set) var milestone = false
    private var steps: Task<Void, Never>?

    var isShown: Bool { wipe != nil }

    func present(_ event: CelebrationEvent, reduceMotion: Bool) {
        steps?.cancel()
        milestone = event.kind == .milestone
        guard !reduceMotion else { stopScale = 1; wipe = 1; return }
        steps = Task { @MainActor in
            withAnimation(Theme.Motion.swell) { stopScale = 1.18 }
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            withAnimation(Theme.Motion.tuck) { stopScale = 0.41 }
            // The tuck, then a beat with nothing moving.
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            wipe = 0
            withAnimation(Theme.Motion.wipe) { wipe = 1 }
            try? await Task.sleep(for: .milliseconds(140))
            stopScale = 1
        }
    }

    func dismiss() {
        steps?.cancel()
        stopScale = 1
        wipe = nil
    }
}
