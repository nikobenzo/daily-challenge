import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// The six scenes. Every scene has the same places: the step marker and Back at the top, one
/// headline, one or two sentences, a picture, the scene's own few controls, and one primary
/// button at the bottom with at most one quiet link under it. Taps only: nothing is typed and
/// nothing moves on by itself.
struct WelcomeView: View {
    let app: PhoneApp
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The ring whose alternatives show in scene 3: the first one a person can change.
    @State private var focus = 1
    @State private var dropFallen = false
    @State private var askingReminders = false
    @State private var choosingDay = false
    @State private var choosingZone = false
    @State private var scroll = ScrollPosition(edge: .top)
    @AccessibilityFocusState private var headlineFocused: Bool

    private var flow: WelcomeFlow { app.welcome }
    private var scene: Int { flow.scene }
    private var now: Date { app.tracker.now }

    var body: some View {
        let scene = self.scene
        ZStack {
            WelcomeLook.ground(scene).ignoresSafeArea()
            // With Reduce Motion each scene is a view of its own, so one cross-fades into the
            // next and nothing travels.
            page(scene)
                .id(reduceMotion ? scene : 0)
                .transition(.opacity)
        }
        .foregroundStyle(Brand.text)
        .tint(Brand.accent)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: flow.play.glasses)
        .sheet(isPresented: $choosingDay) {
            WelcomeStartDaySheet(flow: flow, now: now)
        }
        .sheet(isPresented: $choosingZone) {
            TimeZoneSheet(selection: Binding(get: { flow.play.timeZone },
                                             set: { flow.setTimeZone($0, now: now) }), now: now)
        }
        .onAppear {
            if reduceMotion || scene != 1 {
                dropFallen = true
            } else {
                withAnimation(.easeIn(duration: 0.7).delay(0.4)) { dropFallen = true }
            }
            #if DEBUG
            if let ring = WelcomeFixtures.focusedRing { focus = ring }
            #endif
        }
        .onChange(of: scene) { _, _ in
            scroll.scrollTo(edge: .top)
            headlineFocused = true
        }
    }

    private func page(_ scene: Int) -> some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    copy(scene)
                        .padding(.top, scene == 1 ? 0 : 8)
                    WelcomeStage(scene: scene, content: content, focus: $focus, space: space)
                        .padding(.top, 12)
                        .transition(.opacity)
                    panel(scene)
                        .padding(.top, 12)
                        .padding(.bottom, 8)
                }
                .padding(.horizontal, Brand.Metric.margin)
                .frame(minHeight: proxy.size.height)
                .background { WelcomeTrailActor(scene: scene, space: space) }
                .overlay {
                    WelcomeActors(scene: scene, content: content, focus: focus, dropFallen: dropFallen, ending: ending, space: space)
                }
                .overlay {
                    if scene == 6, case .began = flow.finale { WelcomeConfetti() }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollEdgeEffectHidden(true, for: .all)
            .scrollPosition($scroll)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            topBar(scene)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .padding(.horizontal, Brand.Metric.margin)
                .background(WelcomeLook.ground(scene).ignoresSafeArea(edges: .top))
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar(scene) }
    }

    /// What the picture shows: the draft while the scenes play, the real day on the last scene.
    private var content: WelcomeContent {
        if !flow.isReplay, flow.finale != nil {
            let tracker = app.tracker
            return WelcomeContent(millilitres: tracker.challenge?.summary(on: tracker.today, asOf: tracker.now).waterMillilitres ?? 0,
                                  targets: tracker.todayTargets, hours: .daytime)
        }
        let play = flow.play
        return WelcomeContent(millilitres: play.millilitres, targets: play.targets, hours: play.hours)
    }

    /// The jug's move on the last scene: a cheer when the challenge has just begun, a wave for a
    /// welcome back and for the end of a replay.
    private var ending: JugMove {
        if !flow.isReplay, case .began = flow.finale { return .cheer }
        return .hello
    }

    // MARK: Top

    /// Back at the leading edge from the second scene on, the step marker in the middle, and a
    /// way out of a replay at the trailing edge.
    private func topBar(_ scene: Int) -> some View {
        ZStack {
            WelcomeStepMarker(scene: scene, replay: flow.isReplay)
            HStack {
                if scene > 1, flow.isReplay || scene < 6 {
                    Button { change { flow.back() } } label: {
                        Label("Back", systemImage: "chevron.left").labelStyle(.titleAndIcon)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(TextLinkStyle())
                    .disabled(askingReminders)
                    .accessibilityIdentifier("welcome-back")
                }
                Spacer(minLength: 0)
                if flow.isReplay {
                    Button { flow.endReplay() } label: { Image(systemName: "xmark") }
                        .buttonStyle(IconButtonStyle(size: 44))
                        .accessibilityLabel("Close the replay")
                        .accessibilityIdentifier("welcome-close")
                }
            }
        }
        .frame(minHeight: scene == 1 ? 44 : 52)
    }

    // MARK: Headline and sentences

    @ViewBuilder private func copy(_ scene: Int) -> some View {
        VStack(spacing: scene == 1 ? 6 : 10) {
            headline(scene)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($headlineFocused)
                .accessibilityIdentifier("welcome-headline")
            Text(sentence(scene))
                .brandText(scene == 1 ? .title2 : .headline)
                .fontWeight(scene == 1 ? .bold : .medium)
                .foregroundStyle(Brand.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("welcome-sentence")
        }
        .frame(maxWidth: .infinity)
        .id(scene)
        .transition(.opacity)
    }

    @ViewBuilder private func headline(_ scene: Int) -> some View {
        if scene == 1 {
            WelcomeHello()
        } else {
            Text(headlineText(scene))
                .brandText(.display)
                .foregroundStyle(Brand.text)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func headlineText(_ scene: Int) -> String {
        guard scene == 6 else { return WelcomeWords.headline(scene) }
        if flow.isReplay { return WelcomeWords.replayHeadline }
        return flow.finale.map(WelcomeWords.finaleHeadline) ?? WelcomeWords.headline(6)
    }

    private func sentence(_ scene: Int) -> String {
        guard scene == 6 else { return WelcomeWords.sentence(scene) }
        if flow.isReplay { return WelcomeWords.replaySentence }
        return flow.finale.map(WelcomeWords.finaleSentence) ?? ""
    }

    // MARK: Each scene's own controls

    @ViewBuilder private func panel(_ scene: Int) -> some View {
        Group {
            switch scene {
            case 1:
                note(flow.isReplay ? WelcomeWords.replayNote : WelcomeWords.firstRunNote)
                    .accessibilityIdentifier("welcome-note")
            case 2: WelcomePourPanel(flow: flow)
            case 3: WelcomeFivePanel(flow: flow, focus: focus)
            case 4: WelcomeHoursPanel(flow: flow, reminders: app.reminders)
            case 5: startPanel
            default: finalePanel
            }
        }
        .frame(maxWidth: .infinity)
        .id(scene)
        .transition(.opacity)
    }

    private func note(_ text: String) -> some View {
        Text(text).brandText(.footnote).foregroundStyle(Brand.textSecondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var startPanel: some View {
        let play = flow.play
        return VStack(spacing: 0) {
            SectionSeparator()
            Button { choosingDay = true } label: {
                WelcomeChoiceRow(symbol: "calendar", title: WelcomeWords.startTitle(play, now: now),
                                 detail: WelcomeWords.startDetail(play, now: now))
            }
            .buttonStyle(QuietButtonStyle())
            .accessibilityHint("Pick another start date")
            .accessibilityIdentifier("welcome-start-day")
            SectionSeparator()
            Button { choosingZone = true } label: {
                WelcomeChoiceRow(symbol: "globe", title: WelcomeWords.whereYouLive,
                                 detail: TimeZoneChoices.title(play.timeZone, at: now))
            }
            .buttonStyle(QuietButtonStyle())
            .accessibilityHint("Pick the city whose midnight starts each of your days")
            .accessibilityIdentifier("welcome-zone")
            SectionSeparator()
            note(WelcomeWords.fixedAfterStart).padding(.top, 10)
        }
    }

    @ViewBuilder private var finalePanel: some View {
        VStack(spacing: 12) {
            if flow.isReplay {
                Chip(symbol: "arrow.counterclockwise", text: "Replay", tone: .quiet)
            } else if let finale = flow.finale {
                if let text = WelcomeWords.finaleNote(finale) {
                    note(text)
                        .accessibilityLabel(text.replacingOccurrences(of: "−", with: "minus"))
                        .accessibilityIdentifier("welcome-finale-note")
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { finaleFacts }
                    VStack(spacing: 8) { finaleFacts }
                }
            }
        }
    }

    @ViewBuilder private var finaleFacts: some View {
        let day = app.tracker.dayNumber
        Chip(symbol: "calendar", text: day > 75 ? "Day \(day)" : "Day \(day) of 75", tone: .soft)
        if let reminders = app.reminders, reminders.settings.enabled, reminders.permission == .allowed {
            Chip(symbol: "bell.fill", text: "Water reminders on", tone: .quiet)
        }
    }

    // MARK: Bottom

    /// The primary button, always in the same place, and the one quiet link a scene may have.
    private func bottomBar(_ scene: Int) -> some View {
        VStack(spacing: 2) {
            Button { primary(scene) } label: {
                HStack(spacing: 8) {
                    if askingReminders { ProgressView().tint(Brand.onAccent) }
                    Text(primaryTitle(scene))
                        .brandText(scene == 1 ? .title2 : .headline)
                }
            }
            .buttonStyle(PrimaryPillStyle(size: .large))
            .disabled(askingReminders)
            .accessibilityIdentifier("welcome-primary")
            quiet(scene)
                .frame(minHeight: 48)
                .disabled(askingReminders)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, Brand.Metric.margin)
        .padding(.top, 8)
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity)
        .background(WelcomeLook.ground(scene).ignoresSafeArea(edges: .bottom))
    }

    private func primaryTitle(_ scene: Int) -> String {
        switch scene {
        case 1: return "Let's go"
        case 2: return "Next"
        case 3: return "These are my five"
        case 4: return remindersOffered ? "Turn on water reminders" : "Next"
        case 5: return flow.isReplay ? "Next" : WelcomeWords.startButton(flow.play, now: now)
        default: return flow.isReplay ? "Done" : "Go to Today"
        }
    }

    /// Scene 4 offers the reminders while they are off; a replay only shows them.
    private var remindersOffered: Bool {
        guard !flow.isReplay, let reminders = app.reminders else { return false }
        return !reminders.settings.enabled
    }

    private func primary(_ scene: Int) {
        switch scene {
        case 4 where remindersOffered:
            askingReminders = true
            Task {
                let answer = await flow.turnOnReminders(app.reminders)
                askingReminders = false
                // Not allowed: the scene stays and says so; the button is then "Next".
                if answer == .on, flow.scene == 4 { change { flow.next() } }
            }
        case 5 where !flow.isReplay:
            withAnimation(WelcomeLook.change(reduceMotion: reduceMotion)) { flow.openAccount(starting: true, auth: app.auth) }
        case 6:
            withAnimation(WelcomeLook.change(reduceMotion: reduceMotion)) {
                if flow.isReplay { flow.endReplay() } else { flow.finish() }
            }
        default:
            change { flow.next() }
        }
    }

    @ViewBuilder private func quiet(_ scene: Int) -> some View {
        if scene == 1, !flow.isReplay {
            Button {
                withAnimation(WelcomeLook.change(reduceMotion: reduceMotion)) { flow.openAccount(starting: false, auth: app.auth) }
            } label: {
                Text(WelcomeWords.haveAccount).frame(minHeight: 44)
            }
            .buttonStyle(TextLinkStyle())
            .accessibilityIdentifier("welcome-have-account")
        } else if scene == 4, !flow.isReplay, app.reminders != nil {
            if remindersOffered {
                Button { change { flow.next() } } label: { Text("Not now").frame(minHeight: 44) }
                    .buttonStyle(TextLinkStyle())
                    .accessibilityIdentifier("welcome-not-now")
            } else {
                Button { flow.setReminders(app.reminders, enabled: false) } label: { Text("Turn them off").frame(minHeight: 44) }
                    .buttonStyle(TextLinkStyle())
                    .accessibilityIdentifier("welcome-reminders-off")
            }
        } else {
            Color.clear.frame(height: 1).accessibilityHidden(true)
        }
    }

    private func change(_ body: () -> Void) {
        withAnimation(WelcomeLook.change(reduceMotion: reduceMotion), body)
    }
}

// MARK: Pieces

/// "Hello.", as large as the first scene is drawn: one line, shrinking before it wraps.
private struct WelcomeHello: View {
    @ScaledMetric(relativeTo: .largeTitle) private var size = WelcomeLook.helloSize

    var body: some View {
        Text(WelcomeWords.headline(1))
            .font(.system(size: min(size, 150), weight: .black))
            .tracking(WelcomeLook.helloTracking)
            .foregroundStyle(Brand.text)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity)
    }
}

/// Six marks, the current one longer, over "Step 2 of 6".
private struct WelcomeStepMarker: View {
    let scene: Int
    let replay: Bool

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                ForEach(WelcomeDraft.scenes, id: \.self) { step in
                    Capsule(style: .circular)
                        .fill(step <= scene ? Brand.accent : Brand.separator)
                        .frame(width: step == scene ? 20 : 7, height: 7)
                }
            }
            .accessibilityHidden(true)
            Text(WelcomeWords.step(scene, replay: replay))
                .brandText(.footnote).foregroundStyle(Brand.textSecondary)
                .lineLimit(1)
                .accessibilityIdentifier("welcome-step")
        }
        // Back and the close button share the row at every text size.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 76)
    }
}

/// A row that opens a choice: glyph, title, the present choice under it, a chevron.
private struct WelcomeChoiceRow: View {
    let symbol: String
    let title: String
    let detail: String
    @ScaledMetric(relativeTo: .body) private var iconColumn = 28.0

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 19, weight: .semibold))
                .frame(width: iconColumn).foregroundStyle(Brand.text)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).brandText(.bodyStrong).foregroundStyle(Brand.text)
                Text(detail).brandText(.footnote).foregroundStyle(Brand.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            RowChevron()
        }
        .padding(.vertical, 8)
        .frame(minHeight: Brand.Metric.row)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Scene 2: the day's water so far, the + pill that pours one glass, and a way to take one back.
private struct WelcomePourPanel: View {
    let flow: WelcomeFlow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let play = flow.play
        let water = Challenge.Targets.standard.water
        VStack(spacing: 10) {
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(play.millilitres.formatted()).brandText(.number).monospacedDigit()
                        .contentTransition(.numericText(value: Double(play.millilitres)))
                    Text("ml").brandText(.unit)
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                Text("of \(water.goal.formatted()) today").brandText(.headline).fontWeight(.medium)
                    .foregroundStyle(Brand.textSecondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(play.millilitres.formatted()) of \(water.goal.formatted()) millilitres today")
            .accessibilityIdentifier("welcome-water")
            HStack(spacing: 12) {
                Button { pour { flow.unpour() } } label: { Image(systemName: "minus") }
                    .buttonStyle(IconButtonStyle(size: Brand.Metric.pill))
                    .disabled(play.glasses == 0)
                    .accessibilityLabel("Take one glass back")
                    .accessibilityIdentifier("welcome-unpour")
                Button { pour { flow.pour() } } label: {
                    Text("+ \(water.glass.formatted()) ml").monospacedDigit()
                }
                .buttonStyle(PrimaryPillStyle(expands: false))
                .disabled(!play.canPour)
                .accessibilityLabel("Add \(water.glass.formatted()) millilitres of water")
                .accessibilityIdentifier("welcome-pour")
                // Keeps the + pill in the middle.
                Color.clear.frame(width: Brand.Metric.pill, height: 1).accessibilityHidden(true)
            }
            Text(WelcomeWords.glassCaption(play)).brandText(.footnote).foregroundStyle(Brand.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("welcome-glass-caption")
        }
    }

    private func pour(_ body: () -> Void) {
        withAnimation(reduceMotion ? nil : WelcomeLook.pour, body)
    }
}

/// Scene 3: the alternatives the goal editors offer for the chosen ring, as chips.
private struct WelcomeFivePanel: View {
    let flow: WelcomeFlow
    let focus: Int

    var body: some View {
        let slot = WelcomeContent.slots[min(4, max(0, focus))]
        let targets = flow.play.targets
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: slot.map(GoalWords.role) ?? "Water")
                .accessibilityAddTraits(.isHeader)
            if let slot {
                FlowLayout(spacing: 8) {
                    ForEach(GoalWords.presets(slot)) { preset in
                        let selected = targets[slot] == preset.target
                        Button {
                            withAnimation(Brand.Motion.quick) { flow.pick(preset, for: slot) }
                        } label: { Text(preset.name).frame(minHeight: 44) }
                            .buttonStyle(ChoiceChipStyle(selected: selected))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityIdentifier("welcome-pick-\(preset.name)")
                    }
                }
            }
            Text(WelcomeWords.goalDetail(slot, targets)).brandText(.footnote).foregroundStyle(Brand.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("welcome-goal-detail")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Scene 4: the hours, and exactly what the existing water reminders would do with them.
private struct WelcomeHoursPanel: View {
    let flow: WelcomeFlow
    let reminders: WaterReminderController?
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let hours = flow.play.hours
        let on = !flow.isReplay && reminders?.settings.enabled == true
        let blocked = on && reminders?.permission == .denied
        let plan = hours.settings(from: reminders?.settings ?? WaterReminderSettings(), enabled: true)
        VStack(spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { choices }.fixedSize()
                VStack(spacing: 8) { choices }
            }
            if blocked {
                InlineNotice(symbol: "bell.slash", text: WelcomeWords.remindersBlocked)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(WelcomeWords.remindersBlocked)
                    .accessibilityIdentifier("welcome-reminders-blocked")
            } else {
                Text((on ? WelcomeWords.remindersOn + " " : "") + WelcomeWords.reminderPlan(plan))
                    .brandText(.body).foregroundStyle(Brand.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("welcome-reminder-plan")
            }
            Text(flow.isReplay ? WelcomeWords.reminderReplay : WelcomeWords.reminderScope)
                .brandText(.footnote).foregroundStyle(Brand.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var choices: some View {
        ForEach(WelcomeHours.allCases, id: \.self) { choice in
            let selected = flow.play.hours == choice
            Button {
                withAnimation(Brand.Motion.quick) { flow.choose(choice) }
                flow.setReminders(reminders, enabled: true)
            } label: { Text(textSize >= .xLarge ? choice.shortTitle : choice.title).frame(minHeight: 44) }
            .buttonStyle(ChoiceChipStyle(selected: selected))
            .accessibilityLabel(choice.title)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("welcome-hours-\(choice.rawValue)")
        }
    }
}

/// Scene 5's other start date: today or any earlier day, as setup allows.
struct WelcomeStartDaySheet: View {
    let flow: WelcomeFlow
    let now: Date
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let play = flow.play
        let dates = ChallengeDates(timeZone: play.timeZone)
        NavigationStack {
            PhoneScreen {
                Text("Pick the day your 75 days begin. It can be today or an earlier day, not a later one.")
                    .brandText(.body).foregroundStyle(Brand.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                DatePicker("Day 1", selection: Binding(get: { play.startDate(now: now) },
                                                       set: { flow.setStart($0, now: now) }),
                           in: ...now, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .environment(\.timeZone, dates.timeZone)
                    .environment(\.calendar, dates.calendar)
                    .accessibilityIdentifier("welcome-start-picker")
                Text(WelcomeWords.startTitle(play, now: now) + ". " + WelcomeWords.startDetail(play, now: now))
                    .brandText(.bodyStrong).foregroundStyle(Brand.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("welcome-start-summary")
                if !play.startsToday(now: now) {
                    Button("Make day 1 today") { flow.setStart(nil, now: now) }
                        .buttonStyle(SecondaryPillStyle(tone: .accent))
                        .accessibilityIdentifier("welcome-start-today")
                }
            }
            .navigationTitle("Day 1").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("welcome-start-done")
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        .brandSheet()
    }
}
