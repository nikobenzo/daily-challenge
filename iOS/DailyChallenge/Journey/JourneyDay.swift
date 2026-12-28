import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// One day, opened from the path or the calendar: the five goals as that day had them and what
/// was met, the water with its controls, the day's extras, and its activity, newest first. The
/// rules are the tracker's, unchanged: opening a day is not an edit; a correction needs
/// "Edit this day", and recalculates streaks, drops and badges.
struct JourneyDaySheet: View {
    @Bindable var tracker: TrackerModel
    /// The journey as it stands, for a badge earned on the day.
    let progress: Challenge.Progress?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PhoneScreen(spacing: 16) {
                heading
                    .id("fixture-history-day")
                    .padding(.top, 4)
                RowGroup {
                    SectionSeparator()
                    JourneyDayGoals(tracker: tracker)
                    SectionSeparator()
                    if let badge { earned(badge); SectionSeparator() }
                    if (tracker.summary?.extrasTotal ?? 0) > 0 {
                        extras.padding(.vertical, 14)
                        SectionSeparator()
                    }
                }
                ErrorBanner(tracker: tracker)
                activity
            }
            .navigationTitle("").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("journey-day-done")
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        .brandSheet()
    }

    // MARK: Heading

    private var calendar: Calendar { tracker.dates.calendar }
    private var isToday: Bool { calendar.isDate(tracker.selectedDay, inSameDayAs: tracker.today) }
    private var status: Challenge.DayStatus { tracker.summary?.status ?? .outsideChallenge }

    /// The selected day's challenge day number.
    private var number: Int {
        guard let start = tracker.challenge?.startDate else { return 0 }
        return (calendar.dateComponents([.day], from: start, to: tracker.selectedDay).day ?? 0) + 1
    }

    /// The streak badge earned on the selected day, if any.
    private var badge: Int? {
        guard let days = progress?.days, days.indices.contains(number - 1) else { return nil }
        return days[number - 1].earnedBadge
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Day \(number)").brandText(.display).foregroundStyle(Brand.text)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("journey-day-title")
                    Text(tracker.dates.label(tracker.selectedDay, format: "EEEE d MMMM")).brandText(.bodyStrong)
                        .foregroundStyle(Brand.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("journey-day-date")
                }
                Spacer(minLength: 8)
                Button { step(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(IconButtonStyle(size: 44))
                    .disabled(!canStep(-1))
                    .accessibilityLabel("Previous day")
                    .accessibilityIdentifier("journey-day-previous")
                Button { step(1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(IconButtonStyle(size: 44))
                    .disabled(!canStep(1))
                    .accessibilityLabel("Next day")
                    .accessibilityIdentifier("journey-day-next")
            }
            // The day's state with the unlock beside it, or under it at large text sizes.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { statusChip; Spacer(minLength: 8); edit }
                VStack(alignment: .leading, spacing: 10) { statusChip; edit }
            }
            if !tracker.canEdit, status != .future, status != .outsideChallenge {
                Text("Editing this day can change your streak, drops and badges.")
                    .brandText(.footnote).foregroundStyle(Brand.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var statusChip: some View {
        let name = JourneyWords.statusName(status)
        if isToday {
            Chip(text: "Today", tone: .soft)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Today, \(name)")
                .accessibilityIdentifier("journey-day-status")
        } else {
            // A missed day is said plainly and quietly: no red.
            Chip(symbol: status == .complete ? "checkmark" : nil, text: name, tone: status == .complete ? .accent : .quiet)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(name)
                .accessibilityIdentifier("journey-day-status")
        }
    }

    /// "Editing" while the day can be changed, otherwise the button that unlocks corrections.
    @ViewBuilder private var edit: some View {
        if tracker.canEdit {
            Chip(symbol: "pencil", text: "Editing", tone: .accent)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tracker.isEditingHistory ? "Editing this day" : "Editing today")
                .accessibilityIdentifier("history-editing")
        } else if status != .future, status != .outsideChallenge {
            Button { tracker.enableCorrections() } label: { Label("Edit this day", systemImage: "pencil") }
                .buttonStyle(SecondaryPillStyle(size: .compact, expands: false, tone: .accent))
                .accessibilityLabel("Edit this day")
                .accessibilityHint("Allows corrections to this day. Streaks and milestones recalculate.")
                .accessibilityIdentifier("history-edit")
        }
    }

    private func neighbour(_ offset: Int) -> Date? {
        calendar.date(byAdding: .day, value: offset, to: tracker.selectedDay)
    }

    private func canStep(_ offset: Int) -> Bool {
        guard let day = neighbour(offset), let start = tracker.challenge?.startDate else { return false }
        return day >= start && day <= tracker.today
    }

    /// Another day is another selection: it opens locked, as every day does.
    private func step(_ offset: Int) {
        guard canStep(offset), let day = neighbour(offset) else { return }
        tracker.selectHistoryDay(day)
    }

    // MARK: Badge, extras, activity

    private func earned(_ milestone: Int) -> some View {
        HStack(spacing: 14) {
            JourneyBadgeArt(milestone: milestone, earned: true, size: 56)
            Text("\(JourneyWords.badgeTitle(milestone)) earned on this day").brandText(.bodyStrong).foregroundStyle(Brand.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 72)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("journey-day-badge")
    }

    private var extras: some View {
        VStack(alignment: .leading, spacing: 6) {
            PhoneExtrasHeading(tracker: tracker).id("fixture-extras").frame(maxWidth: .infinity, alignment: .leading)
            PhoneExtrasChecklist(tracker: tracker)
            if !tracker.canEdit {
                Text("Select Edit this day to correct these ticks.")
                    .brandText(.footnote).foregroundStyle(Brand.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var activity: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "clock").font(.system(size: 17, weight: .semibold)).foregroundStyle(Brand.textSecondary)
                    .accessibilityHidden(true)
                SectionLabel(text: "Activity")
                Chip(text: "\(tracker.history.count)")
                Spacer()
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Activity and corrections, \(tracker.history.count)")
            .accessibilityAddTraits(.isHeader)
            if tracker.history.isEmpty {
                Text(status == .missed ? "Nothing was recorded on this day." : "Nothing recorded yet.")
                    .brandText(.footnote).foregroundStyle(Brand.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 12)
            } else {
                let contexts = ActivityWords.contexts(on: tracker.selectedDay, in: tracker.challenge)
                ForEach(tracker.history) { activity in
                    SectionSeparator()
                    row(activity, contexts[activity.id] ?? .init())
                }
            }
        }
    }

    private func row(_ activity: Challenge.Activity, _ context: ActivityWords.Context) -> some View {
        let (glyph, tint) = ActivityWords.icon(activity, in: context)
        return HStack(spacing: 12) {
            PictogramView(glyph, size: 24).foregroundStyle(tint)
            Text(ActivityWords.short(activity, in: context)).brandText(.body).foregroundStyle(Brand.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Text(tracker.dates.label(activity.recordedAt, format: "HH:mm")).brandText(.footnote).monospacedDigit()
                .foregroundStyle(Brand.textSecondary)
        }
        .frame(minHeight: 48)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(ActivityWords.long(activity, in: context)), edited \(tracker.dates.label(activity.recordedAt, format: "d MMM, HH:mm"))")
    }
}

/// The selected day's five goals as rows, under the names and with the amounts that day had:
/// water with its total and pour controls, then the two activities, the diet and the reading.
/// While the day can be edited a row is its own control (tap to tick; the diet cycles pending,
/// clean and missed, and a long press chooses directly); locked, the rows are the day's record.
struct JourneyDayGoals: View {
    @Bindable var tracker: TrackerModel

    private var summary: Challenge.DailySummary? { tracker.summary }
    private var targets: Challenge.Targets { summary?.targets ?? .standard }

    var body: some View {
        VStack(spacing: 0) {
            water
            PhoneWaterControls(tracker: tracker).padding(.bottom, 14)
            SectionSeparator()
            habit(.workout)
            SectionSeparator()
            habit(.walk)
            SectionSeparator()
            diet
            SectionSeparator()
            habit(.bibleReading)
        }
    }

    private var water: some View {
        let ml = summary?.waterMillilitres ?? 0
        let goal = targets.water.goal
        let state: GoalState = summary?.waterComplete == true ? .done : ml == 0 ? .empty : .progress(Double(ml) / Double(max(1, goal)))
        return GoalRow(pictogram: .drop, name: "Water", detail: "\(ml.formatted()) of \(goal.formatted()) ml", state: state)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Water, \(ml.formatted()) of \(goal.formatted()) millilitres")
            .accessibilityIdentifier("water-total")
    }

    private func habit(_ habit: Challenge.Habit) -> some View {
        let slot = GoalWords.slot(habit)
        let target = targets[slot]
        let complete = summary?.completedHabits.contains(habit) ?? false
        return Button { tracker.toggle(habit) } label: {
            GoalRow(pictogram: GoalWords.pictogram(slot, target), name: target.name, detail: GoalWords.detail(slot, target),
                    state: complete ? .done : .empty)
        }
        .buttonStyle(QuietButtonStyle()).disabled(!tracker.canEdit)
        .accessibilityLabel(GoalWords.spoken(slot, target))
        .accessibilityValue(complete ? "Complete" : "Not complete")
        .accessibilityHint(tracker.canEdit ? "Double-tap to \(complete ? "undo" : "mark complete")" : "Select Edit this day to correct it")
        .accessibilityIdentifier("day-\(habit.rawValue)")
    }

    private var diet: some View {
        let state = summary?.diet ?? .pending
        return Button {
            tracker.setDiet(state == .pending ? .clean : state == .clean ? .missed : .pending)
        } label: {
            // A diet the person marked missed is their own answer, so it keeps the brand's
            // missed mark; a goal that was simply not ticked stays an empty circle.
            GoalRow(pictogram: GoalWords.pictogram(.diet, targets.diet), name: targets.diet.name,
                    detail: state == .missed ? "Marked missed" : GoalWords.detail(.diet, targets.diet),
                    state: state == .clean ? .done : state == .missed ? .missed : .empty)
        }
        .buttonStyle(QuietButtonStyle()).disabled(!tracker.canEdit)
        .accessibilityLabel(GoalWords.spoken(.diet, targets.diet)).accessibilityValue(state.rawValue)
        .accessibilityHint(tracker.canEdit ? "Double-tap to cycle pending, clean and missed" : "Select Edit this day to correct it")
        .accessibilityIdentifier("day-diet")
        .contextMenu { PhoneDietMenu(tracker: tracker) }
    }
}
