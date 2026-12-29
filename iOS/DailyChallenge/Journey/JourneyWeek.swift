import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// The current challenge week in numbers, read from the recorded days: how many of the seven are
/// finished, the water drunk, and a total for every goal that has an amount, under the name and in
/// the unit the goal had on each day. An amount is counted for a day its goal was ticked on.
struct JourneyWeekRecap: Equatable {
    struct Total: Equatable, Identifiable {
        let slot: Challenge.TargetSlot
        let name: String
        let unit: Challenge.TargetUnit
        let pictogram: GoalPictogram
        var amount: Int
        var id: String { "\(slot.rawValue)-\(name)-\(unit.rawValue)" }
    }

    /// The first and last day number of the week.
    let days: ClosedRange<Int>
    /// Each of the seven days as the strip shows it.
    let strip: [Challenge.Progress.Day]
    let finished: Int
    let waterMillilitres: Int
    let totals: [Total]

    init(challenge: Challenge, week: [Challenge.Progress.Day], now: Date) {
        strip = week
        days = (week.first?.number ?? 1)...(week.last?.number ?? 7)
        finished = week.filter { $0.status == .complete }.count
        var water = 0
        var totals: [Total] = []
        let slots: [(Challenge.TargetSlot, Challenge.Habit)] = [(.workout, .workout), (.walk, .walk), (.bibleReading, .bibleReading)]
        for day in week where day.status != .future && day.status != .outsideChallenge {
            let summary = challenge.summary(on: day.date, asOf: now)
            water += summary.waterMillilitres
            for (slot, habit) in slots {
                let target = summary.targets[slot]
                guard let amount = target.amount, let unit = target.unit else { continue }
                let earned = summary.completedHabits.contains(habit) ? amount : 0
                if let index = totals.firstIndex(where: { $0.slot == slot && $0.name == target.name && $0.unit == unit }) {
                    totals[index].amount += earned
                } else {
                    totals.append(Total(slot: slot, name: target.name, unit: unit,
                                        pictogram: GoalWords.pictogram(slot, target), amount: earned))
                }
            }
        }
        waterMillilitres = water
        self.totals = totals
    }

    /// "4 of 7 days finished".
    var finishedLine: String { "\(finished) of \(strip.count) days finished" }

    /// "225 min", "40 pages".
    static func amount(_ total: Total) -> String {
        "\(total.amount.formatted()) \(GoalWords.shortUnit(total.unit, total.amount))"
    }

    /// What VoiceOver reads for the whole card.
    var spoken: String {
        var parts = ["This week, days \(days.lowerBound) to \(days.upperBound)", finishedLine,
                     "Water \(GoalWords.litres(waterMillilitres).replacingOccurrences(of: " L", with: " litres"))"]
        parts += totals.map { "\($0.name) \($0.amount.formatted()) \(GoalWords.unitName($0.unit, $0.amount))" }
        return parts.joined(separator: ", ")
    }
}

/// "This week": one small card under the map. Plain numbers; nothing to tap.
struct JourneyWeekCard: View {
    let recap: JourneyWeekRecap

    var body: some View {
        let _ = noteUpdate("JourneyWeekCard")
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { title; Spacer(minLength: 8); range }
                VStack(alignment: .leading, spacing: 2) { title; range }
            }
            HStack(spacing: 0) {
                ForEach(recap.strip) { day in
                    JourneyWeekDot(day: day).frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            Text(recap.finishedLine).brandText(.headline).foregroundStyle(Brand.text)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                row(.drop, "Water", GoalWords.litres(recap.waterMillilitres), tint: Brand.accent)
                ForEach(recap.totals) { total in
                    Brand.separator.frame(height: Brand.Metric.hairline)
                    row(total.pictogram, total.name, JourneyWeekRecap.amount(total), tint: Brand.text)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Brand.surface))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(recap.spoken)
        .accessibilityIdentifier("journey-week")
    }

    private var title: some View {
        Text("This week").brandText(.title2).foregroundStyle(Brand.text).accessibilityAddTraits(.isHeader)
    }

    private var range: some View {
        Text("Days \(recap.days.lowerBound) to \(recap.days.upperBound)").brandText(.footnote).foregroundStyle(Brand.textSecondary)
    }

    private func row(_ pictogram: GoalPictogram, _ name: String, _ amount: String, tint: Color) -> some View {
        let value = Text(amount).brandText(.bodyStrong).fontWeight(.bold).monospacedDigit().foregroundStyle(Brand.text)
        let label = Text(name).brandText(.body).foregroundStyle(Brand.text)
        return HStack(spacing: 12) {
            PictogramView(pictogram, size: 24).foregroundStyle(tint)
            ViewThatFits(in: .horizontal) {
                HStack { label.fixedSize(); Spacer(minLength: 8); value.fixedSize() }
                VStack(alignment: .leading, spacing: 2) { label; value }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 6)
            }
        }
        .frame(minHeight: 44)
    }
}

/// One day of the week on the recap card: a filled tick when finished, a hollow ring when
/// missed, an accent ring for an open today, a quiet disc for a day to come.
private struct JourneyWeekDot: View {
    let day: Challenge.Progress.Day
    private let size: CGFloat = 26

    var body: some View {
        ZStack {
            switch day.status {
            case .complete:
                Circle().fill(Brand.accent)
                Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(Brand.onAccent)
            case .missed:
                Circle().strokeBorder(Brand.outline, lineWidth: 2)
            case .inProgress:
                Circle().strokeBorder(Brand.accent, lineWidth: 3)
            case .future, .outsideChallenge:
                Circle().fill(Brand.inactive)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Compared by what it shows; its buttons do the same thing however often they are made again.
extension JourneyWeekCard: Equatable {
    nonisolated static func == (old: JourneyWeekCard, new: JourneyWeekCard) -> Bool {
        old.recap == new.recap
    }
}
