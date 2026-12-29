import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// Everything the Journey tab shows, worked out once from the tracker and handed down.
struct JourneySnapshot {
    let progress: Challenge.Progress
    let week: JourneyWeekRecap
    /// The picture of the jug that stands on today's step: as full as today's water, and happy
    /// once all five are done.
    let jug: String

    init(challenge: Challenge, now: Date) {
        let progress = challenge.progress(asOf: now)
        self.progress = progress
        week = JourneyWeekRecap(challenge: challenge, week: progress.week, now: now)
        jug = Self.jug(challenge.summary(on: now, asOf: now), complete: progress.today.isComplete)
    }

    /// `JugFill0` … `JugFill8` are the jug at eighths of the day's goal, chosen by the rule
    /// Today's jug uses for its own still (`JugCharacterView.Still`), so the two screens show the
    /// same jug: the empty one only with no water at all, the full one only once the goal is
    /// reached. `JugHappy` is the full jug of a finished day.
    static func jug(_ today: Challenge.DailySummary, complete: Bool) -> String {
        if complete { return "JugHappy" }
        return JugCharacterView.Still.name(millilitres: today.waterMillilitres, goal: today.targets.water.goal)
    }
}

/// `challenge.progress(asOf:)` walks the whole history, so the screen asks for it once per
/// refresh, not once per redraw: the last answer is kept until the clock or the history moves.
@MainActor final class JourneySnapshotCache {
    private struct Key: Equatable {
        let now: Date
        let events: Int
        let owner: UUID
        let start: Date
    }

    private var key: Key?
    private var value: JourneySnapshot?

    func snapshot(_ tracker: TrackerModel) -> JourneySnapshot? {
        guard let challenge = tracker.challenge else {
            key = nil; value = nil
            return nil
        }
        // The history only ever grows (a correction is one more entry), so its length, with the
        // moment asked about, tells whether anything changed.
        let key = Key(now: tracker.now, events: challenge.allActivities.count, owner: challenge.ownerID, start: challenge.startDate)
        if key == self.key, let value { return value }
        let value = JourneySnapshot(challenge: challenge, now: tracker.now)
        self.key = key
        self.value = value
        return value
    }
}

/// Journey, the middle tab: where you stand, the 75 days as one path (or by date, in the
/// calendar), this week in numbers, and the badges. Tapping a day up to today opens it. Drops,
/// level and the next badge are shown here and nowhere else, and "How progress works" explains
/// them: from the header's button wherever the path is scrolled to, and from a row under the numbers.
struct JourneyScreen: View {
    enum Mode: Hashable { case path, calendar }

    @Bindable var tracker: TrackerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var cache = JourneySnapshotCache()
    @State private var viewportHeight: CGFloat = 0
    @State private var mode = Mode.path
    @State private var showingDay = false
    @State private var badge: JourneyBadgeChoice?
    @State private var showingGuide = false
    /// The challenge day the path was last brought to, so it happens once a day, not on every
    /// return to the tab.
    @State private var broughtTo: Int?

    var body: some View {
        let _ = noteUpdate("JourneyScreen")
        if let snapshot = cache.snapshot(tracker) {
            screen(snapshot)
        }
    }

    private func screen(_ snapshot: JourneySnapshot) -> some View {
        let progress = snapshot.progress
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: Brand.Metric.sectionGap) {
                    // The parts below are compared by what they show (`.equatable()`): the tracker
                    // moves its clock and re-reads its history many times a minute, and almost
                    // never does any of it change a step, a figure or a badge.
                    JourneyStanding(progress: progress) {
                        jump("journey-badges", using: proxy)
                    } showGuide: {
                        showingGuide = true
                    }
                    .equatable()
                    VStack(spacing: 14) {
                        Text(progress.isPastLength ? "Your path" : "Your \(progress.length) days")
                            .brandText(.title2).foregroundStyle(Brand.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityAddTraits(.isHeader)
                        BrandSegmented(title: "Show the days as", selection: $mode,
                                       options: [(Mode.path, "Path"), (Mode.calendar, "Calendar")])
                            .accessibilityIdentifier("journey-mode")
                        switch mode {
                        case .path:
                            JourneyMap(progress: progress, jug: snapshot.jug, open: open)
                                .equatable()
                                .padding(.top, 4)
                        case .calendar:
                            if let start = tracker.challenge?.startDate {
                                JourneyCalendar(progress: progress, dates: tracker.dates, start: start, today: tracker.today, open: open)
                            }
                        }
                    }
                    .id("journey-map")
                    JourneyWeekCard(recap: snapshot.week).equatable().id("journey-week")
                    JourneyBadgeShelf(progress: progress, dates: tracker.dates) { badge = $0 }
                        .equatable()
                        .id("journey-badges")
                    ErrorBanner(tracker: tracker)
                }
                .padding(.horizontal, Brand.Metric.margin)
                .padding(.bottom, 32)
                .id("fixture-screen-top")
            }
            .scrollIndicators(.automatic)
            .scrollEdgeEffectHidden(true, for: .all)
            .safeAreaInset(edge: .top, spacing: 0) { header(proxy, day: progress.day) }
            .background(Brand.ground.ignoresSafeArea())
            .foregroundStyle(Brand.text)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.containerSize.height - geometry.contentInsets.top - geometry.contentInsets.bottom
            } action: { _, height in viewportHeight = height }
            .task(id: viewportHeight > 0 ? progress.day : nil) {
                if viewportHeight > 0 { await bringToToday(proxy, day: progress.day) }
            }
            .onChange(of: mode) { _, _ in showDays(proxy) }
        }
        .sheet(isPresented: $showingDay, onDismiss: closeDay) {
            JourneyDaySheet(tracker: tracker, progress: progress)
        }
        .sheet(item: $badge) { choice in
            JourneyBadgeDetail(choice: choice, progress: progress, dates: tracker.dates)
        }
        .sheet(isPresented: $showingGuide) { ProgressGuideSheet(progress: progress) }
        #if DEBUG
        .onAppear { applyFixtureArguments(progress) }
        #endif
    }

    /// Opening a day is a selection, not an edit: the tracker relocks it, as History did.
    private func open(_ day: Challenge.Progress.Day) {
        tracker.selectHistoryDay(day.date)
        showingDay = true
    }

    /// Back on the path, today is the selected day again, locked.
    private func closeDay() {
        tracker.selectHistoryDay(tracker.today)
    }

    /// The path can be many screens tall. Keep a short route to both ends and the calendar
    /// in view even on the last day, without covering a single step.
    private func header(_ proxy: ScrollViewProxy, day: Int) -> some View {
        HStack(spacing: 8) {
            Menu {
                Button("Your progress", systemImage: "chart.bar") { jump("journey-standing", using: proxy) }
                Button("Today on the path", systemImage: "mappin") {
                    if mode == .path { showDays(proxy) } else { mode = .path }
                }
                Button("Calendar", systemImage: "calendar") {
                    if mode == .calendar { showDays(proxy) } else { mode = .calendar }
                }
                Button("This week", systemImage: "calendar.day.timeline.left") { jump("journey-week", using: proxy) }
                Button("Badges", systemImage: "rosette") { jump("journey-badges", using: proxy) }
            } label: {
                HStack(spacing: 8) {
                    Text("Journey").brandText(.display).foregroundStyle(Brand.text)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Image(systemName: "chevron.down").font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Brand.textSecondary)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(QuietButtonStyle())
            .accessibilityLabel("Journey, day \(day)")
            .accessibilityHint("Jump to progress, today, the calendar, this week or badges")
            .accessibilityIdentifier("journey-navigation")
            Spacer(minLength: 0)
            // The sync state is Me's. This corner explains the numbers instead.
            Button { showingGuide = true } label: { Image(systemName: "questionmark") }
                .buttonStyle(IconButtonStyle(size: 40))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityLabel(ProgressGuide.title)
                .accessibilityHint(ProgressGuide.hint)
                .accessibilityIdentifier("journey-guide-button")
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, Brand.Metric.margin)
        .padding(.vertical, 8)
        .background(Brand.ground.ignoresSafeArea(edges: .top))
    }

    private func jump(_ id: String, using proxy: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : Brand.Motion.progress) { proxy.scrollTo(id, anchor: .top) }
    }

    private func showDays(_ proxy: ScrollViewProxy) {
        if mode == .path {
            let metrics = JourneyMapMetrics.forTextSize(typeSize)
            let day = tracker.dayNumber
            let layout = JourneyMapLayout(days: day, columns: metrics.columns)
            proxy.scrollTo(layout.openingAnchor(day: day, height: viewportHeight, metrics: metrics), anchor: .top)
        } else {
            proxy.scrollTo("journey-map", anchor: .top)
        }
    }

    /// Open around today once per day, preserving the reader's place on return to the tab.
    private func bringToToday(_ proxy: ScrollViewProxy, day: Int) async {
        guard broughtTo != day else { return }
        #if DEBUG
        if let requested = PhoneFixtures.scrollAnchor, requested.hasPrefix("journey-") || requested == "fixture-screen-top" {
            // Apply a capture's requested position after scene restoration.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            proxy.scrollTo(requested, anchor: .top)
            broughtTo = day
            return
        }
        #endif
        showDays(proxy)
        broughtTo = day
    }

    #if DEBUG
    /// Fixture launches can open on a day, a badge or the calendar (JourneyFixtures.swift).
    private func applyFixtureArguments(_ progress: Challenge.Progress) {
        guard PhoneFixtures.isFixtureLaunch, !JourneyFixtureArguments.applied else { return }
        JourneyFixtureArguments.applied = true
        if JourneyFixtureArguments.showsCalendar { mode = .calendar }
        if JourneyFixtureArguments.showsGuide {
            showingGuide = true
            return
        }
        if let choice = JourneyFixtureArguments.badge,
           choice != .comeback || progress.comeback != .unavailable {
            badge = choice
            return
        }
        if let number = JourneyFixtureArguments.day, number > 0, progress.days.indices.contains(number - 1),
           progress.days[number - 1].status != .future {
            open(progress.days[number - 1])
        } else if JourneyFixtureArguments.opensSelectedDay {
            // The History fixtures chose their day (and whether it is unlocked) while seeding.
            showingDay = true
        }
    }
    #endif
}
