import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// The top of Today: "Day 12 of 75" with the streak beside it (from day 1 on), and the date on a
/// quiet line of its own. Nothing here changes when a goal is ticked or a glass is poured: drops, level and badges
/// are Journey's, and the sync state is Me's (docs/ios-today.md).
struct TodayHeader: View {
    let tracker: TrackerModel
    let progress: Challenge.Progress
    /// The flame grows with the streak's words.
    @ScaledMetric(relativeTo: .body) private var flame = 20.0

    var body: some View {
        let _ = noteUpdate("TodayHeader")
        VStack(alignment: .leading, spacing: 2) {
            // Side by side; at large text sizes the streak moves under the day instead of being cut.
            // The gap is the spacer's alone, so "Day 12 of 75" and its streak still share a line
            // on a 375-point screen.
            if TodayWords.showsStreak(progress) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        day.fixedSize()
                        Spacer(minLength: 12)
                        streak.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        day
                        streak
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                // Before the start: "Starts in 3 days" alone. There is no streak to speak of yet.
                day
            }
            date
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }

    /// Days until day 1, for a challenge that has not started.
    private var startsIn: Int {
        guard let start = tracker.challenge?.startDate else { return 0 }
        return max(0, tracker.dates.calendar.dateComponents([.day], from: tracker.today, to: start).day ?? 0)
    }

    private var day: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(TodayWords.dayTitle(progress, startsIn: startsIn)).brandText(.display)
                .monospacedDigit()
            if let outOf = TodayWords.dayOutOf(progress) {
                Text(outOf).brandText(.title2).fontWeight(.regular)
            }
        }
        .foregroundStyle(Brand.text)
        .lineLimit(1).minimumScaleFactor(0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TodayWords.spokenDay(progress, startsIn: startsIn))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("today-day")
    }

    private var streak: some View {
        let count = progress.currentStreak
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "flame.fill").font(.system(size: flame, weight: .bold))
                .foregroundStyle(count > 0 ? Brand.detail : Brand.outline)
            Text(TodayWords.streak(count)).brandText(.bodyStrong).fontWeight(.bold).monospacedDigit()
                .foregroundStyle(count > 0 ? Brand.text : Brand.textSecondary)
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Current streak: \(TodayWords.days(count)). Goal: 75 days.")
        .accessibilityIdentifier("streak-current")
    }

    private var date: some View {
        Text(tracker.dates.label(tracker.today, format: "EEEE d MMMM"))
            .brandText(.body).foregroundStyle(Brand.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("today-date")
    }
}

/// Sync has kept failing: one steady line and a way to try again. It reads the same however many
/// changes are waiting and whether or not a retry is running, so it never moves while the day is
/// logged. It shows once the problem has lasted and goes once sync works again (SyncStatus.swift).
struct TodaySyncProblem: View {
    let problem: SyncCalm.Problem
    let retry: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
        layout {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                // The glyph grows with the words beside it.
                Image(systemName: problem == .clockAhead ? "clock.badge.exclamationmark" : "exclamationmark.icloud")
                    .font(Brand.Font.footnote.weight(.semibold)).foregroundStyle(Brand.detail)
                    .accessibilityHidden(true)
                Text(SyncStatusWords.problemLine(problem)).brandText(.footnote).foregroundStyle(Brand.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("today-sync-problem")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(SyncStatusWords.problemAction(problem), action: retry)
                .buttonStyle(TextLinkStyle())
                .lineLimit(1).fixedSize()
                .frame(minHeight: 44)
                .accessibilityHint("Syncs your challenge now")
                .accessibilityIdentifier("today-sync-retry")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
