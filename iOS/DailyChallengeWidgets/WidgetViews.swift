import ChallengeCore
import ChallengeSyncKit
import SwiftUI
import WidgetKit

// The widgets in the Soft 3D look (docs/ios-widgets-look.md): the brand ground through the
// container background, the jug as a still of the app's 3D model at the day's water level
// (WidgetJug.swift), heavy tabular numbers with a smaller unit, the goals as pictograms with
// their own names over a ring, a filled check or an empty circle, and pills for the actions.
// Colours come from `WidgetInk` (WidgetStyle.swift), so each view draws in colour on the Home
// Screen and by opacity alone on tinted and clear Home Screens and on the Lock Screen.
//
// What a widget does has not changed: the kinds, families, intents, deep links, timelines and
// spoken labels are the ones it always had.

struct WidgetSurface<Content: View>: View {
    let entry: ChallengeWidgetEntry
    let destination: String
    @ViewBuilder let content: () -> Content
    @Environment(\.widgetFamily) private var family
    @WidgetInked private var ink
    var body: some View {
        Group {
            if entry.state == .ready { content() }
            else if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    WidgetJugGlyph(progress: 0).frame(height: 44).offset(x: -2)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Daily Challenge. " + entry.state.message)
            } else {
                WidgetStatusView(state: entry.state, compact: family == .systemSmall)
            }
        }
        .modifier(WidgetPrivacy())
        .foregroundStyle(ink.text)
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .modifier(WidgetBackground(accessory: family == .accessoryCircular))
        .widgetURL(URL(string: "daily-challenge://\(destination)")!)
        .privacySensitive()
    }
}

/// Privacy redaction covers text, but a path can still show a water level or a tick.
/// Replace the entire private surface, including its accessibility tree, with a constant mark.
struct WidgetPrivacy: ViewModifier {
    @Environment(\.redactionReasons) private var reasons

    func body(content: Content) -> some View {
        if reasons.contains(.privacy) {
            Image(systemName: "lock.fill")
                .font(.title2)
                .accessibilityLabel("Daily Challenge, locked")
                .unredacted()
        } else {
            content
        }
    }
}

private struct WidgetBackground: ViewModifier {
    let accessory: Bool
    func body(content: Content) -> some View {
        if accessory { content.containerBackground(.clear, for: .widget) }
        else { content.containerBackground(Brand.ground, for: .widget) }
    }
}

/// Signed out, no challenge, or storage the widget cannot read: calm, no cached data. The jug
/// greets (sign in, set up) or sleeps (nothing to show). Small stacks it over the words; medium
/// and large stand it beside them.
struct WidgetStatusView: View {
    let state: ChallengeWidgetEntry.State
    var compact = false
    @WidgetInked private var ink

    private var picture: WidgetJugPicture { state == .unavailable ? .sleep : .hello }

    var body: some View {
        Group {
            if compact {
                VStack(spacing: 6) {
                    WidgetJugView(picture: picture, progress: 0.5).padding(.top, -4)
                    message(alignment: .center).frame(maxWidth: .infinity)
                    open
                }
            } else {
                HStack(spacing: 18) {
                    WidgetJugView(picture: picture, progress: 0.5, alignment: .bottom)
                        .frame(width: 104).padding(.vertical, -4)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Daily Challenge").widgetText(.headline).foregroundStyle(ink.textSecondary).lineLimit(1)
                        message(alignment: .leading)
                        open.padding(.top, 2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 150)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Daily Challenge, " + state.message)
    }

    private func message(alignment: TextAlignment) -> some View {
        Text(state.message).widgetText(compact ? .label : .headline).foregroundStyle(ink.text)
            .multilineTextAlignment(alignment)
            .lineLimit(3).minimumScaleFactor(0.8)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The look of the brand's pill, not a control: the whole widget opens the app.
    private var open: some View {
        HStack(spacing: 4) {
            Text("Open").widgetText(.label)
            Image(systemName: "arrow.up.forward").font(.system(size: 10).weight(.heavy))
        }
        .foregroundStyle(ink.onPill)
        .padding(.horizontal, 12).frame(minHeight: 26)
        .background { WidgetControlBackground() }
        .accessibilityHidden(true)
    }
}

/// Extension builds wrap a control in its App Intent button. The app target compiles
/// these views for in-process renders and draws the same label without an intent.
/// Without a binding (placeholders, previews) the label stays read-only.
struct WidgetControl<Label: View>: View {
    let request: WidgetActionRequest?
    var enabled = true
    @ViewBuilder let label: () -> Label
    var body: some View {
        #if WIDGET_EXTENSION
        if let request, enabled { WidgetIntentButton(request: request, label: label()) } else { label() }
        #else
        label()
        #endif
    }
}

/// The quiet challenge-date label ("10 Oct · Jersey").
struct WidgetDateLabel: View {
    let entry: ChallengeWidgetEntry
    @WidgetInked private var ink
    var body: some View {
        Text(entry.dateLabel).widgetText(.small).foregroundStyle(ink.textSecondary)
            .lineLimit(1).minimumScaleFactor(0.8)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .layoutPriority(-1)
            .accessibilityLabel("Challenge day " + entry.dateLabel)
    }
}

// MARK: Water

struct WaterWidgetView: View {
    let entry: ChallengeWidgetEntry
    var familyOverride: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var widgetFamily
    private var family: WidgetFamily { familyOverride ?? widgetFamily }
    private var amount: Int { entry.summary?.waterMillilitres ?? 0 }
    /// That day's own goal and glass size: 4,000 and 450 ml unless changed.
    private var water: Challenge.WaterTarget { entry.summary?.targets.water ?? Challenge.Targets.standard.water }
    private var goalMet: Bool { amount >= water.goal }
    @WidgetInked private var ink
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Totals roll to the new value as the jug changes level.
    private var rolling: ContentTransition { reduceMotion ? .opacity : .numericText(value: Double(amount)) }

    var body: some View {
        // Fixed widget sizes: the total and controls stop growing at the largest standard text
        // size, and the jug takes the room they leave; VoiceOver still reads the full value.
        switch family {
        case .accessoryCircular: WaterAccessoryView(entry: entry)
        case .systemSmall: small.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        default: medium.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
    }

    /// Habit taps only reload Daily requirements, so this picture must depend on water alone.
    private var jug: some View {
        WidgetJugView(picture: .fill(WidgetJugLevel.step(millilitres: amount, goal: water.goal)),
                      progress: WidgetJugLevel.progress(millilitres: amount, goal: water.goal))
    }

    /// The design's small widget, the jug over the total, with the two controls it always had.
    private var small: some View {
        VStack(spacing: 0) {
            // Into the top margin a little: the room is the jug's.
            jug.padding(.top, -8)
            total(.smallNumber, unit: .smallUnit)
            HStack(spacing: 8) { minus(size: 36); plus(height: 36) }.padding(.top, 4)
        }
    }

    private var medium: some View {
        HStack(spacing: 14) {
            jug.frame(width: 108).padding(.vertical, -5)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(entry.dayNumber.map { "Day \($0)" } ?? "Starts soon").widgetText(.headline)
                        .monospacedDigit().lineLimit(1).fixedSize()
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 4)
                    WidgetDateLabel(entry: entry)
                }
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 0) {
                    total(.number, unit: .unit)
                    Text(detail).widgetText(.caption).monospacedDigit()
                        .foregroundStyle(goalMet ? ink.accent : ink.textSecondary)
                        .lineLimit(1).minimumScaleFactor(0.75).contentTransition(rolling)
                }
                .modifier(WaterValue(amount: amount, goal: water.goal))
                .animation(reduceMotion ? WidgetMotion.dissolve : WidgetMotion.fill, value: amount)
                Spacer(minLength: 6)
                HStack(spacing: 8) { minus(size: 40); plus(height: 40) }
            }
        }
    }

    /// "of 4,000 · 2 glasses to go", then "of 4,000 · goal met".
    private var detail: String {
        let glasses = WidgetJugLevel.glassesToGo(millilitres: amount, goal: water.goal, glass: water.glass)
        let left = glasses == 0 ? "goal met" : glasses == 1 ? "1 glass to go" : "\(glasses) glasses to go"
        return "of \(water.goal.formatted()) · \(left)"
    }

    /// The count with its unit smaller on the same baseline, in tabular figures.
    private func total(_ number: WidgetType, unit: WidgetType) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(amount.formatted()).widgetText(number).monospacedDigit().contentTransition(rolling)
            Text("ml").widgetText(unit)
        }
        .foregroundStyle(ink.text)
        .lineLimit(1).minimumScaleFactor(0.6)
        .modifier(WaterValue(amount: amount, goal: water.goal))
        .animation(reduceMotion ? WidgetMotion.dissolve : WidgetMotion.fill, value: amount)
    }

    /// Minus targets today's latest active pour; with none it is disabled (and a
    /// stale invocation is a no-op in the recorder).
    private var canUndo: Bool { !(entry.summary?.activePours.isEmpty ?? true) }

    private func plus(height: CGFloat) -> some View {
        WidgetControl(request: entry.binding.map { WidgetActionRequest(.pour, binding: $0) }) {
            WidgetPourPill(height: height, quiet: goalMet, glass: water.glass)
        }
    }

    private func minus(size: CGFloat) -> some View {
        WidgetControl(request: entry.binding.map { WidgetActionRequest(.undoPour, binding: $0) }, enabled: canUndo) {
            WidgetUndoButton(size: size, enabled: canUndo)
        }
    }
}

/// Water's spoken value: the actual millilitres (uncapped) against that day's goal.
private struct WaterValue: ViewModifier {
    let amount: Int
    let goal: Int
    func body(content: Content) -> some View {
        content.accessibilityElement(children: .ignore)
            .accessibilityLabel("Water, \(amount.formatted()) of \(goal.formatted()) millilitres"
                + (amount > goal ? ", goal exceeded" : amount == goal ? ", goal met" : ""))
    }
}

/// D-W2: Lock Screen water only, read-only, redacted while locked (privacy-sensitive
/// surface). The one-colour jug at the day's level over litres to one decimal, rounded down so
/// 3,990 ml never reads 4.0; the jug is full at that day's goal while the number stays uncapped.
struct WaterAccessoryView: View {
    let entry: ChallengeWidgetEntry
    var body: some View {
        let amount = entry.summary?.waterMillilitres ?? 0
        let goal = entry.summary?.targets.water.goal ?? Challenge.Targets.standard.water.goal
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                // The handle makes the shape heavier on the right: nudged left, the belly is centred.
                WidgetJugGlyph(progress: WidgetJugLevel.progress(millilitres: amount, goal: goal))
                    .frame(height: 38).offset(x: -2)
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text((Double(amount) / 1_000).formatted(.number.precision(.fractionLength(1)).rounded(rule: .down)))
                        .font(.system(size: 15).weight(.heavy)).monospacedDigit()
                    Text("L").font(.system(size: 11).weight(.heavy))
                }
                .lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.top, 3).padding(.bottom, 5)
            .widgetAccentable()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Water, \(amount.formatted()) of \(goal.formatted()) millilitres")
    }
}

// MARK: Requirements

/// The day's five goals as the design's medium widget: "Day 12", the streak, then five columns,
/// each a pictogram, the goal's own name and its mark. Water shows its percentage and is read
/// only (the Water widget pours); the other four are the buttons they always were.
struct RequirementsWidgetView: View {
    let entry: ChallengeWidgetEntry
    @WidgetInked private var ink
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Two activities can use the same pictogram. Keep their names even at large sizes.
        let useRows = typeSize.isAccessibilitySize || Challenge.TargetSlot.allCases.contains { targets[$0].name.count > 10 }
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                day
                Spacer(minLength: 4)
                streak
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            // The columns take the height the header leaves and size their parts to it, so the
            // row also fits the shorter widgets of smaller phones.
            GeometryReader { proxy in
                let metrics = WidgetGoalColumnMetrics(height: proxy.size.height, large: useRows)
                if useRows {
                    HStack(spacing: 8) {
                        waterColumn(metrics).frame(width: 52)
                        VStack(spacing: 0) {
                            HStack(spacing: 10) { habit(.workout, metrics); habit(.walk, metrics) }
                            HStack(spacing: 10) { diet(metrics); habit(.bibleReading, metrics) }
                        }
                    }
                } else {
                    HStack(alignment: .top, spacing: 0) {
                        waterColumn(metrics)
                        habit(.workout, metrics)
                        habit(.walk, metrics)
                        diet(metrics)
                        habit(.bibleReading, metrics)
                    }
                }
            }
            // The names stop growing at extra large, where five still fit side by side.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
    }

    /// "Day 12", with a check once all five are complete.
    private var day: some View {
        let complete = entry.summary?.isComplete == true
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(entry.dayNumber.map { "Day \($0)" } ?? "Starts soon").widgetText(.title).monospacedDigit()
                .foregroundStyle(ink.text).lineLimit(1).minimumScaleFactor(0.7)
            if complete {
                Image(systemName: "checkmark").font(.system(size: 15).weight(.heavy)).foregroundStyle(ink.accent)
                    .widgetAccentable()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spokenDay(entry.dayNumber, complete: complete))
        .accessibilityAddTraits(.isHeader)
    }

    static func spokenDay(_ day: Int?, complete: Bool) -> String {
        guard let day else { return "Challenge starts soon" }
        let length = Challenge.Progress.length
        let label = day > length ? "Day \(day)" : "Day \(day) of \(length)"
        return complete ? label + ", all five complete" : label
    }

    /// The flame and "11-day streak". Without a streak the flame is quiet and the words say so.
    private var streak: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: "flame.fill").font(.system(size: 15).weight(.bold))
                .foregroundStyle(entry.streak > 0 ? ink.detail : ink.outline)
            Text(entry.streak > 0 ? "\(entry.streak)-day streak" : "No streak yet")
                .widgetText(.headline).monospacedDigit().foregroundStyle(ink.text)
        }
        .lineLimit(1).fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Current streak: \(entry.streak) days")
    }

    /// The entry day's names, icons and amounts: the standard five unless changed.
    private var targets: Challenge.Targets { entry.summary?.targets ?? .standard }

    /// Water: the drop in the accent, a ring with the percentage of that day's goal, the check
    /// once it is reached. Read only: a tap here opens the app, like the widget's ground.
    private func waterColumn(_ metrics: WidgetGoalColumnMetrics) -> some View {
        let amount = entry.summary?.waterMillilitres ?? 0
        let goal = targets.water.goal
        let state: WidgetGoalState = amount >= goal ? .done
            : .progress(percent: WidgetJugLevel.percent(millilitres: amount, goal: goal))
        return column(.drop, "Water", state, metrics,
                      spoken: "Water, \(amount.formatted()) of \(goal.formatted()) millilitres"
                        + (amount > goal ? ", goal exceeded" : amount == goal ? ", goal met" : ""))
    }

    private func habit(_ habit: Challenge.Habit, _ metrics: WidgetGoalColumnMetrics) -> some View {
        let slot = GoalWords.slot(habit)
        let done = entry.summary?.completedHabits.contains(habit) == true
        return WidgetControl(request: entry.binding.map { WidgetActionRequest(.toggleHabit(habit), binding: $0) }) {
            column(GoalWords.pictogram(slot, targets[slot]), targets[slot].name, done ? .done : .pending, metrics,
                   spoken: "\(GoalWords.spoken(slot, targets[slot])), \(done ? "done" : "pending")")
        }
    }

    /// D-W1: pending ↔ clean from the widget. A missed day is never changed here;
    /// its column links into the app, which keeps the full cycle.
    @ViewBuilder private func diet(_ metrics: WidgetGoalColumnMetrics) -> some View {
        if entry.summary?.diet == .missed {
            Link(destination: URL(string: "daily-challenge://today")!) {
                column(GoalWords.pictogram(.diet, targets.diet), targets.diet.name, .missed, metrics,
                       spoken: "\(GoalWords.dietName(targets.diet)), missed. Opens Daily Challenge to change it")
            }
        } else {
            let clean = entry.summary?.diet == .clean
            WidgetControl(request: entry.binding.map { WidgetActionRequest(.toggleDiet, binding: $0) }) {
                column(GoalWords.pictogram(.diet, targets.diet), targets.diet.name, clean ? .done : .pending, metrics,
                       spoken: "\(GoalWords.spoken(.diet, targets.diet)), \(clean ? "done" : "pending")")
            }
        }
    }

    /// The whole cell is the tap area, in both the five-column and two-row layouts.
    private func column(_ pictogram: GoalPictogram, _ name: String, _ state: WidgetGoalState,
                        _ metrics: WidgetGoalColumnMetrics, spoken: String) -> some View {
        Group {
            if metrics.name == 0 && pictogram != .drop {
                let longName = name.count > 10
                HStack(spacing: 3) {
                    PictogramView(pictogram, size: 18).foregroundStyle(ink.text)
                    Text(name).widgetText(longName ? .label : .headline)
                        .foregroundStyle(state == .missed ? ink.danger : ink.text)
                        .multilineTextAlignment(.leading).allowsTightening(true)
                        .lineLimit(longName ? 3 : name.contains(where: \.isWhitespace) ? 2 : 1)
                        .lineSpacing(-1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    WidgetGoalMark(state: state, size: 20)
                }
            } else {
                VStack(spacing: 0) {
                    PictogramView(pictogram, size: metrics.pictogram)
                        .foregroundStyle(pictogram == .drop ? ink.accent : ink.text)
                        .widgetAccentable(pictogram == .drop)
                    if metrics.name > 0 {
                        WidgetGoalName(name: name, missed: state == .missed).frame(height: metrics.name).padding(.top, 2)
                    }
                    Spacer(minLength: 0)
                    WidgetGoalMark(state: state, size: metrics.mark)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }
}

/// The sizes of a goal column's parts for the height the row is given. The standard layout
/// keeps the name's two-line box and gives the rest to the pictogram and the mark; the
/// two-row layout uses these measurements for the water column alone.
struct WidgetGoalColumnMetrics: Equatable {
    let pictogram: CGFloat
    /// The name's box; 0 in the large-type layout.
    let name: CGFloat
    /// The diameter of the check and the empty circle. The mark's box is a quarter larger.
    let mark: CGFloat

    init(height: CGFloat, large: Bool) {
        if large {
            pictogram = min(36, max(24, height * 0.38))
            name = 0
            mark = min(42, max(26, (height - pictogram - 6) / 1.25))
        } else {
            pictogram = min(26, max(20, height * 0.27))
            name = 28
            mark = min(32, max(24, (height - pictogram - name - 3) / 1.25))
        }
    }

    /// What the parts need, top to bottom.
    var height: CGFloat { pictogram + (name > 0 ? name + 2 : 0) + mark * 1.25 }
}

/// A goal's name under its pictogram: on one line at the label size when that fits the column.
/// A longer single word shrinks a little; a longer name of several words goes on two lines at
/// the small size (which does not grow with the text size, so two lines always fit the box),
/// then shrinks, then truncates. VoiceOver reads the full name from the column.
struct WidgetGoalName: View {
    let name: String
    var missed = false
    @WidgetInked private var ink

    var body: some View {
        Group {
            if name.contains(where: \.isWhitespace) {
                ViewThatFits(in: .horizontal) {
                    Text(name).widgetText(.label).lineLimit(1).fixedSize()
                    Text(name).widgetText(.smallLabel).lineLimit(2).minimumScaleFactor(0.85)
                        .multilineTextAlignment(.center).lineSpacing(-1)
                        .dynamicTypeSize(...DynamicTypeSize.large)
                }
            } else {
                Text(name).widgetText(.label).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .foregroundStyle(missed ? ink.danger : ink.text)
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity)
    }
}

// MARK: Extras

struct ExtrasWidgetView: View {
    let entry: ChallengeWidgetEntry
    var familyOverride: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var widgetFamily
    private var family: WidgetFamily { familyOverride ?? widgetFamily }
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @WidgetInked private var ink
    /// A row's mark: 21 pt, a little larger beside larger text.
    @ScaledMetric(relativeTo: .subheadline) private var scaledCheck = 21.0
    private var check: CGFloat { min(30, max(21, scaledCheck)) }

    /// No scrolling in a widget: medium shows three rows, large all ten at standard
    /// sizes. Accessibility sizes show fewer rows; the overflow link stays.
    static func visibleRows(large: Bool, accessibility: Bool) -> Int {
        accessibility ? (large ? 5 : 1) : (large ? 10 : 3)
    }

    var body: some View {
        let summary = entry.summary
        let extras = summary?.extras ?? []
        let large = family == .systemLarge
        let limit = Self.visibleRows(large: large, accessibility: typeSize.isAccessibilitySize)
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Extras").widgetText(.headline).foregroundStyle(ink.text)
                    if !extras.isEmpty {
                        Text("\(summary?.extrasDone ?? 0) of \(extras.count)").widgetText(.caption).monospacedDigit()
                            .foregroundStyle(ink.textSecondary)
                    }
                }
                .lineLimit(1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(extras.isEmpty ? "Extras" : "Extras, \(summary?.extrasDone ?? 0) of \(extras.count) done")
                .accessibilityAddTraits(.isHeader)
                .layoutPriority(1)
                Spacer(minLength: 4)
                WidgetDateLabel(entry: entry)
            }
            .padding(.bottom, 2)
            if extras.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Add your own to-dos").widgetText(.body).foregroundStyle(ink.text)
                    Text("Optional daily ticks that never affect the five or your streak.")
                        .widgetText(.caption).foregroundStyle(ink.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxHeight: .infinity, alignment: .center)
                .accessibilityElement(children: .combine)
            } else {
                ForEach(extras.prefix(limit)) { extra in
                    row(extra, done: summary?.completedExtras.contains(extra.id) == true,
                        late: summary?.isLate(extra) == true, large: large,
                        repeats: summary.flatMap { GoalWords.repeatCaption(extra.schedule(on: $0.interval.start)) })
                }
                Spacer(minLength: 0)
                if extras.count > limit {
                    Link(destination: URL(string: "daily-challenge://extras")!) {
                        HStack(spacing: 3) {
                            Text("Open all \(extras.count) extras").widgetText(.label)
                            Image(systemName: "chevron.right").font(.system(size: 9).weight(.heavy))
                        }
                        .foregroundStyle(ink.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .widgetAccentable()
                    }
                    .accessibilityLabel("Open all \(extras.count) extras")
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The app's checklist row: filled accent check or empty circle, title dimmed when done,
    /// "Late" once it has carried over, or how it repeats. The check springs in over the
    /// circle (Reduce Motion: fades) when the entry changes.
    private func row(_ extra: Challenge.Extra, done: Bool, late: Bool, large: Bool, repeats: String?) -> some View {
        WidgetControl(request: entry.binding.map { WidgetActionRequest(.toggleExtra(extra.id), binding: $0) }) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().strokeBorder(ink.outline, lineWidth: 1.5).frame(width: check, height: check)
                        .opacity(done ? 0 : 1)
                    if done {
                        WidgetCheck(size: check)
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.3).combined(with: .opacity))
                    }
                }
                .frame(width: check + 1, height: check + 1)
                Text(extra.title).widgetText(.body)
                    .foregroundStyle(done ? ink.textSecondary : ink.text)
                    .lineLimit(1).truncationMode(.tail)
                    .layoutPriority(1)
                if late {
                    Text("Late").widgetText(.label).foregroundStyle(ink.danger).lineLimit(1).fixedSize()
                        .accessibilityHidden(true)
                }
                if let repeats {
                    Text(repeats).widgetText(.caption).foregroundStyle(ink.textSecondary).lineLimit(1)
                }
            }
            .animation(reduceMotion ? WidgetMotion.dissolve : WidgetMotion.tick, value: done)
            .frame(maxWidth: .infinity, minHeight: large ? 28 : 27, alignment: .leading)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(extra.title + (late ? ", late" : "") + (repeats.map { ", \($0)" } ?? "")
                                + (done ? ", done" : ", pending"))
        }
    }
}
