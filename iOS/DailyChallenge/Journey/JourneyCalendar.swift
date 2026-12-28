import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// The same days by date: a month at a time, for jumping to a day you remember by its date.
/// A finished day is a filled disc, a missed day a hollow ring, today has the accent ring, and a
/// day outside the challenge or still to come is a quiet numeral. Tapping a day opens it, as on
/// the path.
struct JourneyCalendar: View {
    let progress: Challenge.Progress
    let dates: ChallengeDates
    /// The first challenge day and today, the ends of what can be opened.
    let start: Date
    let today: Date
    let open: (Challenge.Progress.Day) -> Void
    @State private var month = Date()

    private static let daySize: CGFloat = 44

    var body: some View {
        let _ = noteUpdate("JourneyCalendar")
        // Every recorded day by its date. After a long history the map draws only its latest
        // days, but `progress.days` still holds them all.
        let days = Dictionary(progress.days.map { ($0.date, $0) }, uniquingKeysWith: { first, _ in first })
        VStack(spacing: 12) {
            HStack {
                Button { changeMonth(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(IconButtonStyle(size: 44))
                    .disabled(month <= monthStart(start))
                    .accessibilityLabel("Previous month")
                Spacer()
                Text(dates.label(month, format: "MMMM yyyy")).brandText(.headline)
                    .foregroundStyle(Brand.text)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("journey-calendar-month")
                Spacer()
                Button { changeMonth(1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(IconButtonStyle(size: 44))
                    .disabled(month >= monthStart(today))
                    .accessibilityLabel("Next month")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, label in
                    Text(label).font(Brand.Font.label).foregroundStyle(Brand.textSecondary)
                        .accessibilityHidden(true)
                }
                ForEach(0..<leadingBlanks, id: \.self) { _ in Color.clear.frame(height: Self.daySize) }
                ForEach(daysInMonth, id: \.self) { date in cell(date, days[date]) }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        .onAppear { month = monthStart(today) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journey-calendar")
    }

    private var leadingBlanks: Int {
        (dates.calendar.component(.weekday, from: month) - dates.calendar.firstWeekday + 7) % 7
    }

    private var daysInMonth: [Date] {
        guard let range = dates.calendar.range(of: .day, in: .month, for: month) else { return [] }
        return range.compactMap { dates.calendar.date(byAdding: .day, value: $0 - 1, to: month) }
            .map { dates.calendar.startOfDay(for: $0) }
    }

    private func cell(_ date: Date, _ day: Challenge.Progress.Day?) -> some View {
        let status = day?.status ?? .outsideChallenge
        let allowed = day != nil && status != .future && status != .outsideChallenge
        let number = Text("\(dates.calendar.component(.day, from: date))").font(Brand.Font.label).monospacedDigit()
        let size = Self.daySize
        let words = [dates.label(date, format: "d MMMM yyyy"), day.map { "day \($0.number)" },
                     day.map(JourneyWords.stepStatus) ?? "outside the challenge"].compactMap { $0 }.joined(separator: ", ")
        return Button { if let day { open(day) } } label: {
            ZStack {
                if status == .complete {
                    Circle().fill(Brand.accentSoft)
                    number.foregroundStyle(Brand.onAccentSoft)
                } else if status == .missed {
                    Circle().strokeBorder(Brand.outline, lineWidth: 2)
                    number.foregroundStyle(Brand.text)
                } else if allowed {
                    Circle().fill(Brand.surface)
                    number.foregroundStyle(Brand.text)
                } else {
                    number.foregroundStyle(Brand.textSecondary)
                }
                // Today keeps its ring whatever else it is.
                if day?.isToday == true { Circle().strokeBorder(Brand.accent, lineWidth: 3) }
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(QuietButtonStyle()).disabled(!allowed)
        .accessibilityLabel(words)
        .accessibilityHint(allowed ? "Opens this day" : "")
    }

    private func monthStart(_ date: Date) -> Date {
        dates.calendar.dateInterval(of: .month, for: date)!.start
    }

    private func changeMonth(_ offset: Int) {
        month = dates.calendar.date(byAdding: .month, value: offset, to: month)!
    }
}
