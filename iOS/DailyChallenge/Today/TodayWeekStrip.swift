import ChallengeCore
import SwiftUI

/// The seven days of `progress.week`: finished days ticked, today in the filled accent circle, a
/// day that was not finished marked quietly, and the day the next badge can be earned on shown as
/// that badge. The strip is one button that opens Journey, where the days, drops and badges are
/// told in full. Before the challenge starts, one line under it says when day 1 is.
struct TodayWeekStrip: View {
    let progress: Challenge.Progress
    /// "Monday 12 October": day 1, for a challenge that has not started.
    let firstDay: String
    let openJourney: () -> Void

    var body: some View {
        let _ = noteUpdate("TodayWeekStrip")
        VStack(spacing: 6) {
            Button(action: openJourney) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(progress.week) { day in
                        TodayWeekDay(day: day, next: progress.nextBadge).frame(maxWidth: .infinity)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(QuietButtonStyle())
            // Seven fixed drawings across: their numbers stop growing at the largest standard size.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(TodayWords.spokenWeek(progress))
            .accessibilityHint("Opens Journey")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("today-week")
            if let line = TodayWords.startLine(progress, firstDay: firstDay) {
                Text(line)
                    .brandText(.footnote).foregroundStyle(Brand.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("today-start-line")
            }
        }
    }
}

/// One day of the strip.
struct TodayWeekDay: View {
    let day: Challenge.Progress.Day
    let next: Challenge.Progress.NextBadge?
    private let side: CGFloat = 38

    /// The badge this day shows: one earned on it, or the next one if it can be earned here.
    private var badge: Int? { day.earnedBadge ?? (day.carriesNextBadge ? next?.milestone : nil) }

    var body: some View {
        let _ = noteUpdate("TodayWeekDay")
        VStack(spacing: 0) {
            top.frame(height: side)
            mark.frame(height: 16)
        }
    }

    @ViewBuilder private var top: some View {
        if day.isToday {
            Circle().fill(Brand.accent).frame(width: side, height: side)
                .overlay { number.foregroundStyle(Brand.onAccent) }
        } else if let badge, badge == day.number {
            // The badge's own picture; it carries its number.
            Image("Badge\(badge)").resizable().interpolation(.high).scaledToFit()
                .frame(width: side, height: side)
                .scaleEffect(1.32)
        } else {
            number.foregroundStyle(day.status == .missed ? Brand.textSecondary : Brand.text)
        }
    }

    private var number: some View {
        Text("\(day.number)").brandText(.headline).fontWeight(.heavy).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.6)
    }

    /// Keep the day number legible after a reset, when the badge can have a different number.
    @ViewBuilder private var mark: some View {
        HStack(spacing: 1) {
            if day.status == .complete {
                Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy)).foregroundStyle(Brand.accent)
            } else if day.status == .missed {
                Capsule(style: .circular).fill(Brand.outline).frame(width: 12, height: 3)
            }
            if let badge, day.isToday || badge != day.number {
                Image("Badge\(badge)").resizable().interpolation(.high).scaledToFit().frame(height: 20)
            }
        }
    }
}
