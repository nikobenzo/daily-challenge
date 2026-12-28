import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// Today: the five ring gauges, the water jug and its controls, the extras and the streak, as
/// flat sections separated by hairlines.
struct TodayScreen: View {
    @Bindable var tracker: TrackerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var date: some View {
        Text(tracker.dates.label(tracker.today, format: "EEEE d MMMM"))
            .brandText(.bodyStrong).foregroundStyle(Brand.textSecondary)
    }

    var body: some View {
        let complete = tracker.summary?.isComplete == true
        PhoneScreen(spacing: 16) {
            PhoneHeader {
                if tracker.dayNumber > 0 { DayBadge(tracker: tracker) }
            }
            // The date with the sync chip beside it, or under it at large text sizes.
            ViewThatFits(in: .horizontal) {
                HStack {
                    date.lineLimit(1).fixedSize()
                    Spacer(minLength: 8)
                    SyncChip(tracker: tracker)
                }
                VStack(alignment: .leading, spacing: 8) {
                    date
                    SyncChip(tracker: tracker)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            RowGroup {
                SectionSeparator()
                PhoneRingRow(tracker: tracker)
                    .padding(.vertical, 20)
                SectionSeparator()
                if complete {
                    CompletionBand(day: tracker.dayNumber)
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    SectionSeparator()
                }
                PhoneWaterSection(tracker: tracker)
                    .padding(.vertical, 20)
                SectionSeparator()
                PhoneExtrasSection(tracker: tracker).id("fixture-extras")
                SectionSeparator()
                PhoneStreakRow(streaks: tracker.streaks)
                    .padding(.vertical, 16)
                SectionSeparator()
            }
            .animation(reduceMotion ? nil : Brand.Motion.band, value: complete)
            ErrorBanner(tracker: tracker)
        }
    }
}

/// Water, Workout, Walk, Diet, Bible, or the names the selected day's targets give
/// them. Water mirrors the jug; the four habit rings are the habit controls (tap to toggle;
/// diet cycles, and a long press chooses directly). At accessibility text sizes the rings
/// wrap onto two rows.
struct PhoneRingRow: View {
    @Bindable var tracker: TrackerModel
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                Grid(horizontalSpacing: 14, verticalSpacing: 14) {
                    GridRow { water; habit(.workout); habit(.walk) }
                    GridRow { diet; habit(.bibleReading) }
                }
            } else {
                HStack(spacing: 0) {
                    water.frame(maxWidth: .infinity)
                    habit(.workout).frame(maxWidth: .infinity)
                    habit(.walk).frame(maxWidth: .infinity)
                    diet.frame(maxWidth: .infinity)
                    habit(.bibleReading).frame(maxWidth: .infinity)
                }
            }
        }
        // The rings are fixed 64 pt drawings; their labels stop growing at the largest standard size.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var closed: Bool { tracker.summary?.status == .missed }
    private var targets: Challenge.Targets { tracker.summary?.targets ?? .standard }
    /// A chosen name shrinks, then truncates, inside its ring's share of the row.
    private let labelWidth: CGFloat = 70

    private var water: some View {
        let ml = tracker.summary?.waterMillilitres ?? 0
        let goal = targets.water.goal
        let state: RingGauge.State = tracker.summary?.waterComplete == true ? .done
            : closed ? .missed : ml == 0 ? .pending : .progress(Double(ml) / Double(goal))
        return RingGauge(pictogram: .drop, label: "Water", state: state, showsPercent: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Water")
            .accessibilityValue("\(ml) of \(goal.formatted()) millilitres")
            .accessibilityIdentifier("ring-water")
    }

    private func habit(_ habit: Challenge.Habit) -> some View {
        let slot = GoalWords.slot(habit)
        let target = targets[slot]
        let complete = tracker.summary?.completedHabits.contains(habit) ?? false
        return Button { tracker.toggle(habit) } label: {
            RingGauge(pictogram: GoalWords.pictogram(slot, target), label: target.name,
                      state: complete ? .done : closed ? .missed : .pending, labelWidth: labelWidth)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!tracker.canEdit)
        .accessibilityLabel(GoalWords.spoken(slot, target))
        .accessibilityValue(complete ? "Complete" : "Not complete")
        .accessibilityHint("Double-tap to \(complete ? "undo" : "mark complete")")
        .accessibilityIdentifier("ring-\(habit.rawValue)")
    }

    private var diet: some View {
        let state = tracker.summary?.diet ?? .pending
        let ring: RingGauge.State = state == .clean ? .done : state == .missed || closed ? .missed : .pending
        return Button {
            tracker.setDiet(state == .pending ? .clean : state == .clean ? .missed : .pending)
        } label: {
            RingGauge(pictogram: GoalWords.pictogram(.diet, targets.diet), label: targets.diet.name, state: ring,
                      labelWidth: labelWidth)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!tracker.canEdit)
        .accessibilityLabel(GoalWords.spoken(.diet, targets.diet)).accessibilityValue(state.rawValue)
        .accessibilityHint("Double-tap to cycle pending, clean and missed")
        .accessibilityIdentifier("ring-diet")
        .contextMenu { PhoneDietMenu(tracker: tracker) }
    }
}

struct PhoneDietMenu: View {
    let tracker: TrackerModel

    var body: some View {
        ForEach([Challenge.DietState.pending, .clean, .missed], id: \.self) { value in
            Button(value.rawValue.capitalized) { tracker.setDiet(value) }.disabled(!tracker.canEdit)
        }
    }
}

/// "All five complete! / Day 12 counts toward your streak".
struct CompletionBand: View {
    let day: Int

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.seal.fill").font(.system(size: 30))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("All five complete!").brandText(.headline)
                Text("Day \(day) counts toward your streak").brandText(.footnote)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Brand.onAccentSoft)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Brand.accentSoft))
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

/// The jug beside the total, then the pour controls across the full width; stacked at
/// accessibility text sizes.
struct PhoneWaterSection: View {
    @Bindable var tracker: TrackerModel
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let ml = tracker.summary?.waterMillilitres ?? 0
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(spacing: 18))
        VStack(spacing: 18) {
            layout {
                JugCharacterView(millilitres: ml, goal: tracker.summary?.targets.water.goal ?? 4_000)
                    .accessibilityIdentifier("water-jug")
                WaterTotal(tracker: tracker)
                Spacer(minLength: 0)
            }
            PhoneWaterControls(tracker: tracker)
        }
        .overlay { CompletionEffect(event: tracker.celebration) }
    }
}

/// "2,250 ml" with "of 4,000" under it, against the selected day's goal. `compact` is the
/// smaller size for a day's card in the calendar.
struct WaterTotal: View {
    let tracker: TrackerModel
    var compact = false

    var body: some View {
        let ml = tracker.summary?.waterMillilitres ?? 0
        let complete = tracker.summary?.waterComplete == true
        let goal = tracker.summary?.targets.water.goal ?? Challenge.Targets.standard.water.goal
        let layout = compact ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
        layout {
            MetricText(value: ml.formatted(), unit: "ml", style: compact ? .title : .number, unitStyle: compact ? .headline : .unit)
                .minimumScaleFactor(0.6)
            Text("of \(goal.formatted())").brandText(compact ? .body : .headline).fontWeight(.medium)
                .foregroundStyle(complete ? Brand.accent : Brand.textSecondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(ml) of \(goal.formatted()) millilitres")
        .accessibilityIdentifier("water-total")
    }
}

/// −, + the selected day's glass (450 ml unless changed) and ⋯ (custom pour).
struct PhoneWaterControls: View {
    @Bindable var tracker: TrackerModel
    @State private var showingCustom = false
    @State private var customAmount = ""

    var body: some View {
        let size = Brand.Metric.pill
        HStack(spacing: 12) {
            Button { tracker.undoWater() } label: { Image(systemName: "minus") }
                .buttonStyle(IconButtonStyle(size: size))
                .disabled(!tracker.canUndo)
                .accessibilityLabel("Undo latest water pour")
                .accessibilityIdentifier("water-undo")
            add
            Button { customAmount = ""; showingCustom = true } label: { Image(systemName: "ellipsis") }
                .buttonStyle(IconButtonStyle(size: size))
                .disabled(!tracker.canEdit)
                .accessibilityLabel("Custom pour")
                .accessibilityIdentifier("water-custom")
        }
        .alert("Custom pour", isPresented: $showingCustom) {
            TextField("Amount in ml", text: $customAmount).keyboardType(.numberPad)
            Button("Cancel", role: .cancel) {}
            Button("Add") { tracker.addCustomWater(customAmount) }
        } message: {
            Text("Whole millilitres, such as 250.")
        }
    }

    /// Primary until the goal is met, then the quieter outlined pill.
    @ViewBuilder private var add: some View {
        let glass = tracker.summary?.targets.water.glass ?? Challenge.Targets.standard.water.glass
        let label = Text("+ \(glass.formatted()) ml").monospacedDigit()
        Group {
            if tracker.summary?.waterComplete == true {
                Button { tracker.addWater() } label: { label }
                    .buttonStyle(SecondaryPillStyle())
            } else {
                Button { tracker.addWater() } label: { label }
                    .buttonStyle(PrimaryPillStyle())
            }
        }
        .disabled(!tracker.canEdit)
        .accessibilityLabel("Add \(glass.formatted()) millilitres of water")
        .accessibilityIdentifier("water-add")
    }
}

/// The flame and "12 / 75 days", with the best streak (and any 75-day milestones) as chips.
struct PhoneStreakRow: View {
    let streaks: Challenge.StreakSummary?

    var body: some View {
        let current = streaks?.current ?? 0
        let best = streaks?.best ?? 0
        let milestones = streaks?.milestones.count ?? 0
        HStack(spacing: 10) {
            Image(systemName: "flame.fill").font(.system(size: 24))
                .foregroundStyle(Brand.detail)
                .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(current)").brandText(.title).fontWeight(.heavy).foregroundStyle(Brand.text).monospacedDigit()
                Text("/ 75 days").brandText(.bodyStrong).foregroundStyle(Brand.textSecondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Current streak: \(current) days. Goal: 75 days.")
            .accessibilityIdentifier("streak-current")
            Spacer()
            if milestones > 0 {
                Chip(symbol: "rosette", text: "\(milestones)", tone: .soft)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(milestones) milestone\(milestones == 1 ? "" : "s")")
            }
            Chip(symbol: "trophy.fill", text: "\(best)")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Best streak: \(best) days")
        }
    }
}
