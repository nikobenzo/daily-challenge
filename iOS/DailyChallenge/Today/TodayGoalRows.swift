import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// The five goals as rows, with the names and pictograms the selected day's targets give them.
/// Water mirrors the jug as a ring with its percentage; the two activities and the reading are
/// ticked and unticked by a tap on their row; the diet has its two answers written out.
struct TodayGoalRows: View {
    @Bindable var tracker: TrackerModel
    let feel: TodayFeel

    private var summary: Challenge.DailySummary? { tracker.summary }
    /// The selected day has closed unfinished: what was not done shows as not done.
    private var closed: Bool { summary?.status == .missed }
    private var targets: Challenge.Targets { summary?.targets ?? .standard }

    var body: some View {
        let _ = noteUpdate("TodayGoalRows")
        RowGroup {
            water
            SectionSeparator()
            habit(.workout, row: 1)
            SectionSeparator()
            habit(.walk, row: 2)
            SectionSeparator()
            TodayDietRow(tracker: tracker, feel: feel, target: targets.diet, closed: closed)
            SectionSeparator()
            habit(.bibleReading, row: 4)
        }
    }

    private var water: some View {
        let ml = summary?.waterMillilitres ?? 0
        let goal = targets.water.goal
        let state: GoalState = summary?.waterComplete == true ? .done
            : closed ? .missed : .progress(Double(ml) / Double(max(goal, 1)))
        return GoalRow(pictogram: .drop, name: "Water", state: state)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Water")
            .accessibilityValue("\(ml) of \(goal.formatted()) millilitres")
            .accessibilityIdentifier("ring-water")
    }

    private func habit(_ habit: Challenge.Habit, row: Int) -> some View {
        let slot = GoalWords.slot(habit)
        let target = targets[slot]
        let complete = summary?.completedHabits.contains(habit) ?? false
        return Button { feel.perform(on: tracker, row: row) { tracker.toggle(habit) } } label: {
            GoalRow(pictogram: GoalWords.pictogram(slot, target), name: target.name,
                    state: complete ? .done : closed ? .missed : .empty, minimumHeight: 48)
        }
        // Not `.plain`: a day that cannot be edited keeps its ticks readable instead of dimmed.
        .buttonStyle(QuietButtonStyle()).disabled(!tracker.canEdit)
        .accessibilityLabel(GoalWords.spoken(slot, target))
        .accessibilityValue(complete ? "Complete" : "Not complete")
        .accessibilityHint("Double-tap to \(complete ? "undo" : "mark complete")")
        .accessibilityIdentifier("ring-\(habit.rawValue)")
    }
}

/// The diet goal. It has three states (not yet, yes, not today), so nothing is hidden behind one
/// tap or a long press: while it is not answered, its two answers are written out under it. A yes
/// is a tick like any other row's, and a tap takes it back; "Not today" stays written under the
/// name with a plain way to change it. A tap on the row never turns one answer into the other.
struct TodayDietRow: View {
    @Bindable var tracker: TrackerModel
    let feel: TodayFeel
    let target: Challenge.Target
    let closed: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private var state: Challenge.DietState { tracker.summary?.diet ?? .pending }

    var body: some View {
        let _ = noteUpdate("TodayDietRow")
        VStack(alignment: .leading, spacing: 0) {
            // Not yet: a tap answers yes. Answered: a tap puts it back to not yet.
            Button { set(state == .pending ? .clean : .pending) } label: {
                GoalRow(pictogram: GoalWords.pictogram(.diet, target), name: target.name,
                        detail: state == .missed ? TodayWords.dietAnswer(state, target) : nil,
                        state: state == .clean ? .done : closed && state == .pending ? .missed : .empty, minimumHeight: 48)
                    // "Not today" is an answer, not a failure: a quiet dash in the empty circle.
                    .overlay(alignment: .trailing) {
                        if state == .missed {
                            Image(systemName: "minus").font(.system(size: 15, weight: .heavy))
                                .foregroundStyle(Brand.outline)
                                .frame(width: Brand.Metric.stateMark * 1.4)
                                .accessibilityHidden(true)
                        }
                    }
            }
            .buttonStyle(QuietButtonStyle()).disabled(!tracker.canEdit)
            .accessibilityLabel(GoalWords.spoken(.diet, target))
            .accessibilityValue(TodayWords.dietAnswer(state, target))
            .accessibilityHint(state == .pending ? "Double-tap to answer yes" : "Double-tap to take your answer back")
            .accessibilityIdentifier("ring-diet")
            if tracker.canEdit {
                if state == .pending {
                    answers
                } else if state == .missed {
                    Button(TodayWords.dietBack) { set(.pending) }
                        .buttonStyle(TextLinkStyle())
                        .frame(minHeight: 44)
                        .padding(.leading, indent)
                        .accessibilityHint("Puts \(GoalWords.dietName(target)) back to not yet answered")
                        .accessibilityIdentifier("diet-change")
                }
            }
        }
    }

    /// The row's text starts after the pictogram's column.
    private var indent: CGFloat { typeSize.isAccessibilitySize ? 0 : 52 }

    private var answers: some View {
        let layout = typeSize >= .xLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 10))
        return VStack(alignment: .leading, spacing: 8) {
            Text(TodayWords.dietQuestion(target)).brandText(.footnote).foregroundStyle(Brand.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            layout {
                Button(TodayWords.dietYes(target)) { set(.clean) }
                    .buttonStyle(SecondaryPillStyle(size: .compact, tone: .accent))
                    .accessibilityIdentifier("diet-yes")
                Button(TodayWords.dietNo) { set(.missed) }
                    .buttonStyle(SecondaryPillStyle(size: .compact))
                    .accessibilityIdentifier("diet-no")
            }
        }
        .padding(.leading, indent)
        .padding(.bottom, 14)
    }

    private func set(_ answer: Challenge.DietState) {
        feel.perform(on: tracker, row: 3) { tracker.setDiet(answer) }
    }
}

/// The foot of Today: the best streak, and the 75-day milestones once there are any.
struct TodayFoot: View {
    let best: Int
    let milestones: Int

    var body: some View {
        let _ = noteUpdate("TodayFoot")
        HStack(spacing: 10) {
            Label(TodayWords.best(best), systemImage: "trophy.fill")
                .brandText(.bodyStrong).foregroundStyle(Brand.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("streak-best")
            if milestones > 0 {
                Chip(symbol: "rosette", text: "\(milestones)", tone: .soft)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(milestones) 75-day milestone\(milestones == 1 ? "" : "s")")
            }
            Spacer(minLength: 0)
        }
    }
}
