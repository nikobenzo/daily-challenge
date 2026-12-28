import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// The top of Today: "Day 12 of 75" with the streak beside it, the drops and the level under it,
/// and one quiet line with the date and the saved state.
struct TodayHeader: View {
    let tracker: TrackerModel
    let progress: Challenge.Progress

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Side by side; at large text sizes the streak moves under the day instead of being cut.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    day.fixedSize()
                    Spacer(minLength: 8)
                    streak.fixedSize()
                }
                VStack(alignment: .leading, spacing: 8) {
                    day
                    streak
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            drops
            TodayStatusLine(tracker: tracker)
        }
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
            Image(systemName: "flame.fill").font(.system(size: 20, weight: .bold))
                .foregroundStyle(count > 0 ? Brand.detail : Brand.outline)
            Text(TodayWords.streak(count)).brandText(.bodyStrong).fontWeight(.bold).monospacedDigit()
                .foregroundStyle(count > 0 ? Brand.text : Brand.textSecondary)
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Current streak: \(TodayWords.days(count)). Goal: 75 days.")
        .accessibilityIdentifier("streak-current")
    }

    private var drops: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "drop.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(Brand.accent)
                .accessibilityHidden(true)
            Text(TodayWords.drops(progress)).brandText(.bodyStrong).monospacedDigit().foregroundStyle(Brand.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("today-drops")
    }
}

/// The date and the saved state on one quiet line; a tap on the state syncs now. At large text
/// sizes the state moves under the date.
struct TodayStatusLine: View {
    let tracker: TrackerModel
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 8) {
                date.lineLimit(1).fixedSize()
                Spacer(minLength: 8)
                sync
            }
            VStack(alignment: .leading, spacing: 6) {
                date
                sync
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 2)
    }

    private var date: some View {
        Text(tracker.dates.label(tracker.today, format: "EEEE d MMMM"))
            .brandText(.footnote).foregroundStyle(Brand.textSecondary)
            .accessibilityIdentifier("today-date")
    }

    private var sync: some View {
        let state = tracker.syncState
        let failed = if case .unavailable = state { true } else { false }
        return Button {
            guard tracker.syncActive, !tracker.isSyncing else { return }
            Task { await tracker.sync(force: true) }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: SyncWords.symbol(state)).font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(SyncWords.tint(state))
                Text(SyncWords.shortText(state)).brandText(.footnote).monospacedDigit()
                    .foregroundStyle(failed ? Brand.danger : Brand.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(Capsule().fill(Brand.surface))
            // A quiet label on a short line, with a full-size place to tap around it.
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .padding(.vertical, typeSize.isAccessibilitySize ? 0 : -9)
        }
        .buttonStyle(QuietButtonStyle())
        .accessibilityLabel(state.plainText(on: .iPhone))
        .accessibilityHint(tracker.syncActive ? "Syncs your challenge now" : "")
        .accessibilityIdentifier("sync-status")
    }
}
