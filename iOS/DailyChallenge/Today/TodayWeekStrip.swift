import ChallengeCore
import SwiftUI

/// The seven days of `progress.week`: finished days ticked, today in the filled accent circle, a
/// day that was not finished marked quietly, and the day the next badge can be earned on shown as
/// that badge. Under it, one line about the next badge.
struct TodayWeekStrip: View {
    let progress: Challenge.Progress
    /// "Monday 12 October": day 1, for a challenge that has not started.
    let firstDay: String

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(progress.week) { day in
                    TodayWeekDay(day: day, next: progress.nextBadge).frame(maxWidth: .infinity)
                }
            }
            // Seven fixed drawings across: their numbers stop growing at the largest standard size.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("This week")
            .accessibilityIdentifier("today-week")
            Text(TodayWords.badgeLine(progress, firstDay: firstDay))
                .brandText(.footnote).foregroundStyle(Brand.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("today-badge-line")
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
        VStack(spacing: 0) {
            top.frame(height: side)
            mark.frame(height: 16)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([TodayWords.spoken(day), TodayWords.spokenBadge(day, next: next)].compactMap { $0 }
            .joined(separator: ", "))
        .accessibilityAddTraits(day.isToday ? .isSelected : [])
        .accessibilityIdentifier("today-week-day-\(day.number)")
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
