import AppKit
import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// The popup's three tabs, named as on the iPhone.
enum TrackerSection: String, CaseIterable {
    case today = "Today", journey = "Journey", me = "Me"
}

/// The popup's root: the slab with one section on it and, once signed in, the tab bar at
/// its foot. Sync and Quit live in Me; signed out, Quit is in the header.
struct TrackerView: View {
    @Bindable var model: TrackerModel
    @Bindable var auth: ProofModel
    @State var section = TrackerSection.today
    @State private var setupDate = Date()
    /// Defaults to this Mac's zone; fixtures inject one for deterministic renders.
    @State var setupTimeZone = TimeZone.current
    /// The standard five until changed in setup's rows.
    @State var setupTargets = Challenge.Targets.standard
    /// Journey's own three views; a week day pressed on Today opens the calendar.
    @State var journey = JourneyMode.path
    /// A day pressed on Today's week strip, kept until Journey has opened on it.
    @State private var opening: Date?
    @State private var isVisible = false
    @State private var choosingStart = false
    @State private var showingRules = false

    /// Which body the slab shows. A change flips in one frame; only the slab's height travels.
    private enum Content: Hashable { case signedOut, unavailable, checking, setup, today, journey, me }

    private var content: Content {
        if auth.ownerID == nil { return .signedOut }
        if section == .me { return .me }
        if model.store == nil { return .unavailable }
        if model.challenge == nil { return model.canStartChallenge ? .setup : .checking }
        return section == .today ? .today : .journey
    }

    var body: some View {
        AnimatedPopupStack {
            VStack(spacing: 0) {
                sectionBody(content)
                    .id(content)
                    .transition(.identity)
                if let error = model.errorMessage, auth.ownerID != nil, section != .me {
                    HairlineDivider()
                    errorRow(error)
                }
            }
        } foot: {
            if auth.ownerID != nil {
                VStack(spacing: 0) {
                    HairlineDivider()
                    SyncMarkedTabBar(model: model, selection: Binding(get: { section }, set: select),
                                     locked: model.challenge == nil ? [.journey] : [])
                }
            }
        }
        .environment(\.trackerPopupVisible, isVisible)
        .background { PopupVisibilityReader { isVisible = $0 } }
        .environment(\.calendar, model.dates.calendar)
        .environment(\.timeZone, model.dates.timeZone)
        .onAppear {
            auth.start()
            model.activate(ownerID: auth.ownerID)
            model.refresh()
            model.requestSync()
        }
        .onDisappear { isVisible = false }
        // The popup panel is kept between openings: catch up whenever it is shown again.
        .onChange(of: isVisible) { _, visible in
            guard visible else { return }
            model.refresh()
            model.requestSync()
        }
        .onChange(of: auth.ownerID) { _, owner in
            model.activate(ownerID: owner)
            section = .today
        }
        .onChange(of: section) { _, selection in
            if selection == .today { model.showToday() }
            // Journey opens on today, unless a day pressed on Today's week strip is waiting.
            // This runs after `open` has returned, so `open` cannot select the day itself.
            if selection == .journey { model.selectHistoryDay(opening ?? model.today) }
            opening = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: AppDelegate.showToday)) { _ in
            model.showToday()
            select(.today)
        }
        // Only the developer popup probe posts this; it switches exactly as the tab bar does.
        .onReceive(NotificationCenter.default.publisher(for: PopupProbe.selectSection)) { note in
            if auth.ownerID != nil, let value = note.object as? TrackerSection { select(value) }
        }
        // Only the interface tests post this; it opens the day exactly as the week strip does.
        .onReceive(NotificationCenter.default.publisher(for: PopupProbe.openWeekDay)) { note in
            if section == .today, model.challenge != nil, let day = note.object as? Date { open(day) }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
            model.refresh()
            model.requestSync()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.requestSync()
        }
        .task {
            while !Task.isCancelled {
                let current = Date()
                let midnight = model.dates.calendar.dateInterval(of: .day, for: current)!.end
                let seconds = max(0.1, min(30, midnight.timeIntervalSince(current)))
                do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
                if isVisible { model.refresh() }
            }
        }
    }

    private func select(_ value: TrackerSection) {
        guard value != .journey || model.challenge != nil else { return }
        if value == .journey, section != .journey { journey = .path }
        section = value
    }

    /// A day pressed on Today's week strip: that day in Journey's calendar, ready to correct.
    private func open(_ day: Date) {
        journey = .calendar
        guard section != .journey else { return model.selectHistoryDay(day) }
        opening = day
        section = .journey
    }

    // MARK: Sections

    @ViewBuilder
    private func sectionBody(_ content: Content) -> some View {
        switch content {
        case .signedOut:
            VStack(spacing: 0) {
                BrandHeader { QuitKey() }
                HairlineDivider()
                ProofView(model: auth)
            }
        case .me:
            ScrollView {
                AccountView(auth: auth, tracker: model)
                    .frame(minHeight: Theme.Size.wideSectionHeight, alignment: .top)
            }
            .scrollIndicators(.automatic)
            .frame(height: Theme.Size.wideSectionHeight)
            // The "?" and "i" keys of Me's rows open their tips over the section.
            .tips()
        case .unavailable:
            VStack(spacing: 0) {
                BrandHeader { EmptyView() }
                HairlineDivider()
                notice(symbol: "exclamationmark.triangle", title: "History unavailable",
                       detail: "Your saved data has not been reset.") {
                    Button("Try again") { model.reload() }.buttonStyle(KeyStyle.plain())
                }
            }
        case .checking:
            VStack(spacing: 0) {
                BrandHeader { EmptyView() }
                HairlineDivider()
                notice(symbol: "icloud.and.arrow.down", title: "Checking for your existing challenge",
                       detail: "Setup needs a successful server check. Your other Mac may already have a challenge.") {
                    Button { Task { await model.sync(force: true) } } label: {
                        Label("Check again", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(KeyStyle.plain())
                    .disabled(model.isSyncing)
                }
            }
        case .setup:
            setup
        case .today:
            TodayTrackerView(model: model, open: open)
        case .journey:
            JourneyView(model: model, mode: $journey) { select(.today) }
        }
    }

    private func notice<Actions: View>(symbol: String, title: String, detail: String,
                                       @ViewBuilder actions: () -> Actions) -> some View {
        VStack(spacing: 12) {
            HeroIcon(symbol: symbol)
            Text(title).font(Theme.Fonts.appName).foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.center)
            Text(detail).font(Theme.Fonts.caption).foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            actions().padding(.top, 4)
        }
        .padding(.horizontal, Theme.Size.sectionHorizontal)
        .padding(.vertical, Theme.Space.xl)
        .frame(maxWidth: .infinity)
    }

    private func errorRow(_ error: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.danger)
                .accessibilityHidden(true)
            Text(error).font(Theme.Fonts.caption).foregroundStyle(Theme.danger)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 4)
            Button { model.dismissError() } label: { Image(systemName: "xmark") }
                .buttonStyle(RoundKeyStyle(size: 24))
                .accessibilityLabel("Dismiss error").help("Dismiss")
        }
        .padding(.horizontal, Theme.Size.sectionHorizontal)
        .padding(.vertical, Theme.Space.s)
    }

    // MARK: Setup

    private var setupRules: String {
        "Days follow \(setupTimeZone.identifier), midnight to midnight, including daylight saving. "
            + "The start date and time zone can't be changed after you start. "
            + "Your daily goals can change later in Me; earlier days keep the goals they had.\n\n"
            + "Closed unfinished days break the streak. Earlier days need explicit entries. Tracking continues beyond 75.\n\n"
            + "Use the same app account on both Macs. Activity saves locally first, then syncs. Appearance stays on this Mac."
    }

    private var setup: some View {
        let setupDates = ChallengeDates(timeZone: setupTimeZone)
        return VStack(spacing: 0) {
            BrandHeader {
                Button { showingRules = true } label: { Image(systemName: "info") }
                    .buttonStyle(RoundKeyStyle(size: 34))
                    .help(setupRules)
                    .accessibilityLabel("Challenge rules")
                    .popover(isPresented: $showingRules, arrowEdge: .bottom) {
                        Text(setupRules).font(Theme.Fonts.field).foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(16).frame(width: 300).trackerSurface()
                    }
            }
            HairlineDivider()
            VStack(spacing: 6) {
                Text("Your next 75 days").font(Theme.Fonts.display).tracking(Theme.Tracking.display)
                    .foregroundStyle(Theme.textPrimary)
                Text("Every day, midnight to midnight, all five.")
                    .font(Theme.Fonts.link).foregroundStyle(Theme.textSecondary)
            }
            .padding(.top, Theme.Space.m)
            VStack(alignment: .leading, spacing: 2) {
                Eyebrow(text: "Your daily five")
                    .accessibilityAddTraits(.isHeader)
                GoalRows(targets: setupTargets, save: { setupTargets = $0; return nil })
                Text("Change any of these now, or later in Me.")
                    .font(Theme.Fonts.caption).foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, Theme.Size.sectionHorizontal)
            .padding(.top, Theme.Space.m)
            .padding(.bottom, Theme.Space.s)
            HairlineDivider()
            VStack(spacing: 0) {
                SettingRow(symbol: "calendar", title: "Start") {
                    Button { choosingStart = true } label: {
                        chip(setupDates.label(setupDate))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Start date")
                    .accessibilityValue(setupDates.label(setupDate, format: "d MMMM yyyy"))
                    .help("The first day of your challenge. It can't be changed after you start.")
                    .popover(isPresented: $choosingStart, arrowEdge: .bottom) {
                        DatePicker("Start date", selection: $setupDate, in: ...model.now, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .labelsHidden()
                            .padding(12)
                            .environment(\.timeZone, setupTimeZone)
                            .environment(\.calendar, setupDates.calendar)
                            .trackerSurface()
                    }
                }
                .padding(.vertical, 2)
                Theme.separator.frame(height: Theme.Size.rule).padding(.leading, 36)
                TimeZonePicker(selection: $setupTimeZone, now: model.now)
                    .padding(.vertical, 2)
            }
            .padding(.horizontal, Theme.Size.sectionHorizontal)
            HairlineDivider()
            // The one action this screen is about, so it carries the screen's one pulse.
            Button { model.startChallenge(on: setupDate, timeZone: setupTimeZone, targets: setupTargets) } label: {
                Label("Start challenge", systemImage: "play.fill")
            }
            .buttonStyle(KeyStyle.primary(height: Theme.Size.largePill, font: Theme.Fonts.appName))
            .background { PulseRing(outline: .key(radius: Theme.Size.keyRadius), done: 0, of: 1, color: Theme.accent) }
            .padding(.horizontal, Theme.Size.sectionHorizontal + PulseRing.reach - 6)
            // Room for the pulse (12.5 pt each way) and no more: setup is no taller than Journey and Me.
            .padding(.vertical, Theme.Space.m + 2)
        }
    }
}

/// "Thu 8 Oct ›" value chip used by setup rows.
func chip(_ text: String) -> some View {
    HStack(spacing: 6) {
        Text(text).font(Theme.Fonts.link).foregroundStyle(Theme.textPrimary).lineLimit(1)
        Image(systemName: "chevron.right").font(.system(size: 10, weight: .heavy)).foregroundStyle(Theme.textSecondary)
    }
    .padding(.horizontal, 12)
    .frame(height: 32)
    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.surface))
    .contentShape(Rectangle())
}

// MARK: Chrome

/// The mark and the app's name: the header of every screen that is not one of the tabs.
struct BrandHeader<Trailing: View>: View {
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 10) {
            AppMark(size: 30)
            Text("Daily Challenge").font(Theme.Fonts.appName).tracking(Theme.Tracking.appName)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1).fixedSize()
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.horizontal, Theme.Size.sectionHorizontal)
        .frame(height: Theme.Size.headerHeight)
    }
}

/// Quit, as a small round key. Signed in it is a row in Me instead.
struct QuitKey: View {
    var body: some View {
        Button { NSApplication.shared.terminate(nil) } label: { Image(systemName: "power") }
            .buttonStyle(RoundKeyStyle(size: 34))
            .help("Quit Daily Challenge")
            .accessibilityLabel("Quit Daily Challenge")
    }
}

/// Today, Journey and Me at the foot of the slab. The chosen tab wears the pale accent in an
/// accent edge and the change flips in one frame; a locked tab is grey and does not press.
struct TabBar: View {
    @Binding var selection: TrackerSection
    var locked: Set<TrackerSection> = []
    /// Tabs with something that needs looking at, and what to say about it.
    var attention: [TrackerSection: String] = [:]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(TrackerSection.allCases, id: \.self) { tab in
                let selected = tab == selection
                let note = attention[tab]
                Button { selection = tab } label: {
                    HStack(spacing: 8) {
                        TabGlyph(tab: tab, selected: selected).frame(width: 20, height: 20)
                            .overlay(alignment: .topTrailing) {
                                // Trouble is red, and has a shape of its own: a dot ringed in the ground.
                                if note != nil {
                                    Circle().fill(Theme.flame).frame(width: 9, height: 9)
                                        .padding(2).background(Circle().fill(Theme.ground))
                                        .offset(x: 6, y: -5)
                                }
                            }
                        Text(tab.rawValue).font(.system(size: 13, weight: .heavy))
                    }
                }
                .buttonStyle(TabStyle(selected: selected))
                .disabled(locked.contains(tab))
                .accessibilityLabel(tab.rawValue)
                .accessibilityValue(note ?? "")
                .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
                .help(locked.contains(tab) ? "\(tab.rawValue) opens once your challenge has started"
                      : note.map { "\(tab.rawValue): \($0)" } ?? tab.rawValue)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: Theme.Size.tabBarHeight)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Section")
    }
}

/// The tab bar with a mark on Me while sync needs looking at. Sync's state is said in full only
/// on Me, so a failure must be visible from Today and Journey too. It reads the state in a view
/// of its own, so a sync does not run the whole popup's body again.
struct SyncMarkedTabBar: View {
    let model: TrackerModel
    @Binding var selection: TrackerSection
    var locked: Set<TrackerSection> = []

    var body: some View {
        TabBar(selection: $selection, locked: locked,
               attention: Self.note(model.syncState).map { [.me: $0] } ?? [:])
    }

    /// What Me's tab says while sync is failing or the clocks disagree; nil when all is well.
    static func note(_ state: SyncState) -> String? {
        switch state {
        case .unavailable: "sync needs attention"
        case .synced(_, true): "check this Mac's clock"
        case .localOnly, .checking, .savedLocally, .awaitingCheck, .synced: nil
        }
    }
}

private struct TabStyle: ButtonStyle {
    let selected: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        configuration.label
            .foregroundStyle(!isEnabled ? Theme.futureDay : selected ? Theme.accent : Theme.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: Theme.Size.tab)
            .background {
                if selected {
                    shape.fill(Theme.tint)
                    shape.strokeBorder(Theme.accent, lineWidth: Theme.Size.rule)
                } else if configuration.isPressed {
                    shape.fill(Theme.surface)
                }
            }
            .focusHalo(isFocused, shape: shape)
            .contentShape(Rectangle())
            .transaction { $0.animation = nil }
            .pressFeedback(configuration.isPressed)
    }
}

/// A sun on the horizon, a winding path, a person: the iPhone's three.
private struct TabGlyph: View {
    let tab: TrackerSection
    let selected: Bool

    var body: some View {
        switch tab {
        case .today:
            Image(systemName: selected ? "sun.horizon.fill" : "sun.horizon").font(.system(size: 17, weight: .bold))
        case .journey:
            WindingPath().stroke(style: StrokeStyle(lineWidth: selected ? 2.8 : 2.4, lineCap: .round, lineJoin: .round))
                .padding(1)
        case .me:
            Image(systemName: selected ? "person.fill" : "person").font(.system(size: 16, weight: .bold))
        }
    }
}

/// An S of two bends, drawn on a 24-unit grid.
private struct WindingPath: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        path.move(to: point(5, 19.5))
        path.addLine(to: point(14, 19.5))
        path.addArc(center: point(14, 16), radius: 3.5 * s, startAngle: .degrees(90), endAngle: .degrees(-90), clockwise: true)
        path.addLine(to: point(10, 12.5))
        path.addArc(center: point(10, 9), radius: 3.5 * s, startAngle: .degrees(90), endAngle: .degrees(270), clockwise: false)
        path.addLine(to: point(19, 5.5))
        return path
    }
}
