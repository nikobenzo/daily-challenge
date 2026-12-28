import ChallengeCore
import SwiftUI

/// "How progress works": one short entry each for the day count, the streak, badges, drops, the
/// level and the stage. Each says what the thing is and how to get more of it, in the rules' own
/// facts (docs/progress-rules.md), and then gives the person's own numbers as the example.
/// Words only: no views, so every number printed has a test.
struct ProgressGuide: Equatable {
    static let title = "How progress works"
    /// What VoiceOver says the row or button that opens it does.
    static let hint = "Explains days, streaks, badges, drops, levels and stages"

    enum Topic: String, CaseIterable { case day, streak, badges, drops, level, stage }

    struct Entry: Equatable, Identifiable {
        let topic: Topic
        let title: String
        /// What it is and how to get more of it.
        let rule: String
        /// The person's own numbers.
        let yours: String
        var id: String { topic.rawValue }
    }

    let entries: [Entry]

    init(_ progress: Challenge.Progress) {
        entries = Topic.allCases.map { topic in
            switch topic {
            case .day: Self.day(progress)
            case .streak: Self.streak(progress)
            case .badges: Self.badges(progress)
            case .drops: Self.drops(progress)
            case .level: Self.level(progress)
            case .stage: Self.stage(progress)
            }
        }
    }

    subscript(topic: Topic) -> Entry { entries.first { $0.topic == topic }! }

    /// A small count as a word ("five", "ten"), as the app writes them; larger ones as figures.
    static func word(_ number: Int) -> String {
        let words = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
        return words.indices.contains(number - 1) ? words[number - 1] : number.formatted()
    }

    private static func day(_ progress: Challenge.Progress) -> Entry {
        let yours: String
        if progress.day <= 0 {
            yours = "Your day 1 is still to come."
        } else if progress.isPastLength {
            yours = "The challenge runs for \(progress.length) days and the count carries on: today is day \(progress.day)."
        } else {
            yours = "Today is day \(progress.day) of \(progress.length)."
        }
        return Entry(topic: .day, title: "Day",
                     rule: "Days are counted from your start date, one for every day on the calendar, whether or not you finish it.",
                     yours: yours)
    }

    private static func streak(_ progress: Challenge.Progress) -> Entry {
        let best = JourneyWords.days(progress.bestStreak)
        let yours: String
        if progress.currentStreak > 0 {
            yours = "Yours is \(JourneyWords.days(progress.currentStreak)). Your best is \(best)."
        } else if progress.bestStreak > 0 {
            yours = "No streak is running now. Your best is \(best)."
        } else if progress.day > 0 {
            yours = "Finish all five today to start one."
        } else {
            yours = "Yours starts with your first finished day."
        }
        return Entry(topic: .streak, title: "Streak",
                     rule: "The days in a row on which you finished all five goals. Today counts once it is finished, and a missed day starts the streak again.",
                     yours: yours)
    }

    /// The total is Journey's own (`JourneyWords.badgeTally`): the nine streak badges, and the
    /// Comeback badge with them once a day has been missed. The row "3 of 10 badges" and this
    /// entry therefore always give the same count.
    private static func badges(_ progress: Challenge.Progress) -> Entry {
        let milestones = Challenge.Progress.milestones
        let numbers = JourneyWords.list(milestones.map(String.init))
        let (earned, all) = JourneyWords.badgeTally(progress)
        let total = word(all), keep = "You earn each one once and keep it after a missed day."
        let rule: String
        if all > milestones.count {
            let streaks = word(milestones.count).prefix(1).uppercased() + word(milestones.count).dropFirst()
            rule = "There are \(total). \(streaks) are for streaks of \(numbers) days; the Comeback badge is for "
                + "\(word(Challenge.Progress.comebackRun)) finished days in a row straight after a missed day. \(keep)"
        } else {
            rule = "There are \(total), for streaks of \(numbers) days. \(keep)"
        }
        var yours: [String] = []
        if earned == all {
            yours.append("You have all \(total).")
        } else if case .earned = progress.comeback {
            yours.append("You have \(earned) of the \(total), the Comeback badge among them.")
        } else {
            yours.append("You have \(earned) of the \(total).")
        }
        if let next = progress.nextBadge { yours.append(nextBadge(next, in: progress)) }
        // The days still needed for Comeback, in the words Journey uses after a missed day.
        if let comeback = JourneyWords.comebackHint(progress.comeback) { yours.append(comeback) }
        return Entry(topic: .badges, title: "Badges", rule: rule, yours: yours.joined(separator: " "))
    }

    /// The days left are the badge's number less the streak, and an open today is one of them.
    private static func nextBadge(_ next: Challenge.Progress.NextBadge, in progress: Challenge.Progress) -> String {
        let badge = "your \(JourneyWords.badgeTitle(next.milestone))"
        guard progress.day > 0 else { return "Your first finished day earns \(badge)." }
        if !progress.today.isComplete {
            if next.daysLeft <= 1 { return "Finish all five today for \(badge)." }
            if progress.currentStreak == 0 { return "Finish \(next.daysLeft) days in a row, starting today, for \(badge)." }
            return "Finish \(next.daysLeft) more days in a row, today included, for \(badge)."
        }
        return "Finish \(next.daysLeft) more \(next.daysLeft == 1 ? "day" : "days") in a row for \(badge)."
    }

    private static func drops(_ progress: Challenge.Progress) -> Entry {
        let each = word(Challenge.Progress.dropsPerRequirement), bonus = word(Challenge.Progress.completeDayBonus)
        return Entry(topic: .drops, title: "Drops",
                     rule: "You earn \(each) for every goal you finish, and \(bonus) more when you finish all five in a day. Water earns its drop when you reach the day's goal.",
                     yours: "You have \(progress.drops.formatted()). A missed day never takes drops away.")
    }

    private static func level(_ progress: Challenge.Progress) -> Entry {
        let level = progress.level
        let (start, next) = levelBounds(level, drops: progress.drops)
        return Entry(topic: .level, title: "Level",
                     rule: "Levels come from your drops, and each level takes more drops than the one before. A missed day never takes a level away.",
                     yours: "You are on level \(level.number), which starts at \(start.formatted()) drops. Level \(level.number + 1) starts at \(next.formatted()): \(level.dropsToNextLevel.formatted()) to go.")
    }

    /// The drops at which the person's level began and at which the next begins. By the rules
    /// these are 10 × (L − 1)² and 10 × L² for level L; here they are read off what `Level` holds.
    static func levelBounds(_ level: Challenge.Progress.Level, drops: Int) -> (start: Int, next: Int) {
        let start = max(0, drops) - level.dropsIntoLevel
        return (start, start + level.dropsForLevel)
    }

    private static func stage(_ progress: Challenge.Progress) -> Entry {
        let stages = Challenge.Progress.Stage.allCases
        let ranges = stages.enumerated().map { index, stage in
            "\(JourneyWords.stageName(stage)) (\(index == 0 ? "days " : "")\(stage.days.lowerBound) to \(stage.days.upperBound))"
        }
        let name = JourneyWords.stageName(progress.stage)
        let yours: String
        if progress.day <= 0 {
            yours = "You start in \(JourneyWords.stageName(stages[0]))."
        } else if progress.isPastLength {
            yours = "Every day after day \(progress.length) is in \(name)."
        } else {
            yours = "Day \(progress.day) is in \(name)."
        }
        return Entry(topic: .stage, title: "Stage",
                     rule: "The \(progress.length) days come in \(word(stages.count)) stages: \(JourneyWords.list(ranges)). Your stage follows the day count, not your streak.",
                     yours: yours)
    }
}

/// The guide as a sheet: a title, the six entries as rows with hairlines between them, and Done.
struct ProgressGuideSheet: View {
    let progress: Challenge.Progress
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var iconColumn = 30.0

    var body: some View {
        let guide = ProgressGuide(progress)
        #if DEBUG
        ScrollViewReader { proxy in
            sheet(guide).task {
                // `-journey-guide-end`: a capture of the entries below the first screen.
                if JourneyFixtureArguments.showsGuideEnd {
                    try? await Task.sleep(for: .milliseconds(300))
                    proxy.scrollTo("progress-guide-end", anchor: .bottom)
                }
            }
        }
        #else
        sheet(guide)
        #endif
    }

    private func sheet(_ guide: ProgressGuide) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(ProgressGuide.title).brandText(.title).foregroundStyle(Brand.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("progress-guide-title")
                    .padding(.top, 28)
                    .padding(.bottom, 12)
                ForEach(guide.entries) { entry in
                    SectionSeparator()
                    row(entry).padding(.vertical, 16)
                }
                SectionSeparator()
                Button("Done") { dismiss() }
                    .buttonStyle(SecondaryPillStyle(expands: false))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 20)
                    .accessibilityIdentifier("progress-guide-done")
                    .id("progress-guide-end")
            }
            .padding(.horizontal, Brand.Metric.margin)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Brand.ground.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .brandSheet()
    }

    /// The glyph in a column of its own beside the words; at accessibility text sizes it stands
    /// beside the title instead, so the words keep the sheet's whole width.
    private func row(_ entry: ProgressGuide.Entry) -> some View {
        let large = typeSize.isAccessibilitySize
        return HStack(alignment: .firstTextBaseline, spacing: 14) {
            if !large { glyph(entry.topic).frame(width: iconColumn) }
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    if large { glyph(entry.topic) }
                    Text(entry.title).brandText(.headline).foregroundStyle(Brand.text)
                }
                Text(entry.rule).brandText(.body).foregroundStyle(Brand.textSecondary)
                Text(entry.yours).brandText(.bodyStrong).monospacedDigit().foregroundStyle(Brand.text)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.title). \(entry.rule) \(entry.yours)")
        .accessibilityIdentifier("progress-guide-\(entry.topic.rawValue)")
    }

    /// The glyph each thing already wears on Today and Journey: the flame in the red detail, the
    /// drop in the accent, the rest in the text colour.
    @ViewBuilder private func glyph(_ topic: ProgressGuide.Topic) -> some View {
        switch topic {
        case .day: symbol("calendar", Brand.text)
        case .streak: symbol("flame.fill", Brand.detail)
        case .badges: symbol("rosette", Brand.text)
        case .drops: symbol("drop.fill", Brand.accent)
        case .level: symbol("chart.bar.fill", Brand.text)
        case .stage: symbol("flag.fill", Brand.text)
        }
    }

    /// Drawn at the title's size, so it grows with the text.
    private func symbol(_ name: String, _ colour: Color) -> some View {
        Image(systemName: name).font(Brand.Font.headline.weight(.semibold)).foregroundStyle(colour)
    }
}
