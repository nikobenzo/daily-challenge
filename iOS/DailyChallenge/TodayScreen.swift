import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// Today (docs/ios-today.md): the day and the streak, the week, the water with the live jug, what
/// is next, the five goals as rows, the extras, and the best streak. When the last of the five
/// closes, "Day is done" covers the screen once; it can be played again from the finished day.
///
/// Everything shown is what `ChallengeCore` already computes: `progress` is taken once here and
/// handed down, and the rows read the selected day's summary as the screen always has.
struct TodayScreen: View {
    @Bindable var tracker: TrackerModel
    @State private var feel = TodayFeel()
    @State private var dayDone: DayDoneModel?
    /// "Day is done" is owed: the day was finished while this screen was not the one in view.
    @State private var pendingDay: Date?
    @State private var inView = false
    @Environment(\.trackerPopupVisible) private var active
    #if DEBUG
    @State private var openedFixture = false
    #endif
    /// The missed day whose note was put away, so it does not come back all day.
    @AppStorage("today.afterMissPutAway", store: TodayScreen.memory) private var missPutAway = ""

    var body: some View {
        #if DEBUG
        if JugGallery.requested {
            JugGallery()
        } else if PhoneFixtures.reducesMotion {
            screen.environment(\.trackerReduceMotionOverride, true)
        } else {
            screen
        }
        #else
        screen
        #endif
    }

    /// Where this phone remembers what it has put away. Fixture launches forget when they end.
    private static let memory: UserDefaults = {
        #if DEBUG
        if PhoneFixtures.isFixtureLaunch { return UserDefaults(suiteName: "today-fixture-\(UUID().uuidString)") ?? .standard }
        #endif
        return .standard
    }()

    /// Everything the challenge's progress rules say about today, worked out once per pass.
    private func progress() -> Challenge.Progress? { tracker.challenge?.progress(asOf: tracker.now) }

    @ViewBuilder private var screen: some View {
        if let progress = progress() {
            PhoneScreen(spacing: 10) {
                TodayHeader(tracker: tracker, progress: progress)
                ErrorBanner(tracker: tracker)
                if let miss = progress.afterMiss, key(miss) != missPutAway {
                    TodayAfterMiss(miss: miss) { missPutAway = key(miss) }
                }
                TodayWeekStrip(progress: progress, firstDay: firstDay)
                SectionSeparator()
                TodayWaterHero(tracker: tracker, feel: feel, dayComplete: tracker.summary?.isComplete == true)
                    .environment(\.trackerPopupVisible, active && inView && dayDone == nil)
                    .id("today-water")
                RowGroup {
                    TodayNextUp(progress: progress) { celebrate(progress) }.id("today-goals")
                    SectionSeparator()
                    TodayGoalRows(tracker: tracker, feel: feel)
                    SectionSeparator()
                    PhoneExtrasSection(tracker: tracker, feel: feel).id("fixture-extras")
                    SectionSeparator()
                    TodayFoot(best: progress.bestStreak, milestones: progress.bestStreak >= progress.length
                              ? tracker.streaks?.milestones.count ?? 0 : 0)
                        .padding(.vertical, 14)
                }
            }
            #if DEBUG
            .frame(maxWidth: PhoneFixtures.todayWidth)
            #endif
            .sensoryFeedback(trigger: feel.pulse) { _, pulse in pulse.map { TodayFeel.feedback($0.kind) } }
            .onChange(of: tracker.celebration) { _, event in celebrated(event) }
            .onAppear {
                inView = true
                if pendingDay == tracker.today { celebrate(progress) }
                pendingDay = nil
                #if DEBUG
                if PhoneFixtures.showingDayDone, !openedFixture {
                    openedFixture = true
                    celebrate(progress)
                }
                #endif
            }
            .onDisappear { inView = false }
            .fullScreenCover(item: $dayDone) { model in
                DayDoneScreen(model: model, heldAt: heldAt) { close() }
                    #if DEBUG
                    .environment(\.trackerReduceMotionOverride, PhoneFixtures.reducesMotion ? true : nil)
                    #endif
            }
        }
    }

    /// "Monday 12 October": day 1, for the line under the week before the challenge starts.
    private var firstDay: String {
        tracker.challenge.map { tracker.dates.label($0.startDate, format: "EEEE d MMMM") } ?? ""
    }

    private func key(_ miss: Challenge.Progress.AfterMiss) -> String {
        "\(tracker.ownerID?.uuidString ?? "")/\(Int(miss.slippedDate.timeIntervalSince1970))"
    }

    private var heldAt: Double? {
        #if DEBUG
        PhoneFixtures.dayDoneTime
        #else
        nil
        #endif
    }

    // MARK: Day is done

    /// The tracker says something was just finished here, once per day (its ledger is this
    /// phone's own memory, not part of the challenge): the day's five, or the last of the extras.
    private func celebrated(_ event: CelebrationEvent?) {
        guard let event else { return }
        switch event.kind {
        case .daily, .milestone:
            guard inView else { pendingDay = tracker.today; return }
            let owner = tracker.ownerID, day = tracker.today
            // A beat for the last tick to land and be felt before the screen changes.
            Task {
                try? await Task.sleep(for: .milliseconds(550))
                guard day == tracker.today, owner == tracker.ownerID else { return }
                guard inView else { pendingDay = day; return }
                celebrate(progress())
            }
        case .extras:
            feel.play(.jump)
        }
    }

    /// Shows "Day is done" for today, if today is finished. It fades in by itself, so the cover
    /// arrives without the system's slide.
    private func celebrate(_ progress: Challenge.Progress?) {
        guard dayDone == nil, let progress else { return }
        var ending: Int?
        #if DEBUG
        ending = PhoneFixtures.dayEnding
        #endif
        guard let model = DayDoneModel(progress, ending: ending) else { return }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { dayDone = model }
    }

    private func close() {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { dayDone = nil }
    }
}

/// One line between the water and the list: what is next ("Next up: Water · 2 glasses to go"), or,
/// with nothing left, that the day is done and a way to see its celebration again.
struct TodayNextUp: View {
    let progress: Challenge.Progress
    let replay: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text(TodayWords.nextUp(progress)).brandText(.body).foregroundStyle(Brand.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("today-next-up")
            if progress.day > 0, progress.today.isComplete {
                Button("Play it again", action: replay)
                    .buttonStyle(TextLinkStyle())
                    .frame(minHeight: 44)
                    .accessibilityHint("Shows the celebration of day \(progress.day) again")
                    .accessibilityIdentifier("day-done-replay")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 10)
    }
}

// The three pieces below are also a day's card in the calendar (HistoryScreen.swift).

struct PhoneDietMenu: View {
    let tracker: TrackerModel

    var body: some View {
        ForEach([Challenge.DietState.pending, .clean, .missed], id: \.self) { value in
            Button(value.rawValue.capitalized) { tracker.setDiet(value) }.disabled(!tracker.canEdit)
        }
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
