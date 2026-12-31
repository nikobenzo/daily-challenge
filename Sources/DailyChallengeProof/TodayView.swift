import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// Today: the day and its streak, this week, the jug with the day's water and its pour key,
/// the five goals as stops, then the extras. Nothing on Today pulses (the owner's choice, 31
/// December 2026): the "Next up" line names the next thing to do.
struct TodayTrackerView: View {
    @Bindable var model: TrackerModel
    /// A day pressed in the week strip opens in Journey's calendar.
    var open: (Date) -> Void = { _ in }
    @State private var dayDone = DayDonePresenter()
    @Environment(\.trackerReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.trackerPopupVisible) private var visible

    var body: some View {
        // The history is read once per update; every piece below is handed what it shows.
        let progress = model.challenge?.progress(asOf: model.now)
        VStack(spacing: 0) {
            if let progress {
                TodayHeader(model: model, progress: progress)
                WeekStrip(progress: progress, dates: model.dates, open: open)
                if let miss = progress.afterMiss { AfterMissNote(miss: miss) }
            }
            HairlineDivider()
            WaterHero(model: model, dayDone: dayDone)
            if let progress { NextUpLine(progress: progress) }
            HairlineDivider()
            GoalStops(model: model, dayDone: dayDone)
            HairlineDivider()
            // The checklist, or with no extras the slim "Add your own to-dos" row.
            ExtrasSection(model: model)
                .padding(.horizontal, Theme.Size.sectionHorizontal)
                .padding(.vertical, 4)
        }
        // Under the day-done scene nothing of Today is seen: its jug stands still, and the
        // scene's jug is the screen's one actor.
        .environment(\.trackerPopupVisible, visible && !dayDone.isShown)
        // "All extras done!" is a small flourish; the five finishing is the scene below.
        .overlay { CompletionEffect(event: model.celebration?.kind == .extras ? model.celebration : nil) }
        .overlay {
            if let progress, let wipe = dayDone.wipe {
                DayDoneScene(progress: progress, milestone: dayDone.milestone) { dayDone.dismiss() }
                    .mask(alignment: .bottom) {
                        GeometryReader { proxy in
                            Rectangle().frame(height: proxy.size.height * wipe)
                                .frame(maxHeight: .infinity, alignment: .bottom)
                        }
                    }
            }
        }
        .onChange(of: model.celebration) { _, event in
            guard let event, event.kind != .extras, visible else { return }
            dayDone.present(event, reduceMotion: reduceMotionOverride ?? systemReduceMotion)
        }
        .onChange(of: visible) { _, visible in if !visible { dayDone.dismiss() } }
        .onDisappear { dayDone.dismiss() }
        // Only the developer popup probe posts this; it presses the reading stop as a click does.
        .onReceive(NotificationCenter.default.publisher(for: PopupProbe.finishDay)) { _ in
            dayDone.lastPressed = .slot(.bibleReading)
            model.toggle(.bibleReading)
        }
    }
}

// MARK: Header

/// "Day 12 of 75" over the date, with the streak's flame on the right.
struct TodayHeader: View {
    let model: TrackerModel
    let progress: Challenge.Progress

    private var startsIn: Int {
        guard let start = model.challenge?.startDate else { return 0 }
        return max(0, model.dates.calendar.dateComponents([.day], from: model.today, to: start).day ?? 0)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(ProgressWords.dayTitle(progress, startsIn: startsIn))
                        .font(Theme.Fonts.display).tracking(Theme.Tracking.display)
                        .monospacedDigit().foregroundStyle(Theme.textPrimary)
                    if let outOf = ProgressWords.dayOutOf(progress) {
                        Text(outOf).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.textSecondary)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(ProgressWords.spokenDay(progress, startsIn: startsIn))
                .accessibilityAddTraits(.isHeader)
                Text(model.dates.label(model.today, format: "EEEE d MMMM"))
                    .font(Theme.Fonts.caption).foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 8)
            if progress.day > 0 { streak }
        }
        .padding(.horizontal, Theme.Size.sectionHorizontal)
        .padding(.top, 18)
        .padding(.bottom, 10)
    }

    private var streak: some View {
        let count = progress.currentStreak
        return HStack(spacing: 6) {
            Image(systemName: "flame.fill").font(.system(size: 19, weight: .bold))
                .foregroundStyle(count > 0 ? Theme.flame : Theme.line)
            Text(ProgressWords.streak(count)).font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(count > 0 ? Theme.textPrimary : Theme.textSecondary)
        }
        .lineLimit(1).fixedSize()
        .padding(.top, 5)
        .help("Current streak: \(ProgressWords.days(count)). Best: \(ProgressWords.days(progress.bestStreak)).")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Current streak: \(ProgressWords.days(count)). Best streak: \(ProgressWords.days(progress.bestStreak)). Goal: 75 days.")
    }
}

/// This week's seven days: a tick under a finished one, today on an accent disc, the days to
/// come grey, and a badge standing where it was earned or can next be earned.
struct WeekStrip: View {
    let progress: Challenge.Progress
    let dates: ChallengeDates
    var open: (Date) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(progress.week) { day in
                let past = !day.isToday && (day.status == .complete || day.status == .missed)
                Button { open(day.date) } label: {
                    VStack(spacing: 1) {
                        top(day).frame(height: 34)
                        mark(day).frame(height: 13)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(StillStyle())
                .allowsHitTesting(past)
                .help(help(day) + (past ? " Click to open it in Journey." : ""))
                .accessibilityLabel(help(day))
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private func top(_ day: Challenge.Progress.Day) -> some View {
        let number = Text("\(day.number)").font(.system(size: 15, weight: .heavy, design: .rounded))
        if day.isToday {
            number.foregroundStyle(Theme.onAccent)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Theme.accent))
        } else if let badge = day.earnedBadge {
            BadgePicture(milestone: badge, earned: true).frame(width: 34, height: 34)
        } else if day.carriesNextBadge, let next = progress.nextBadge {
            BadgePicture(milestone: next.milestone, earned: false).frame(width: 34, height: 34)
        } else {
            number.foregroundStyle(day.status == .future || day.status == .outsideChallenge ? Theme.futureDay : Theme.textPrimary)
        }
    }

    @ViewBuilder
    private func mark(_ day: Challenge.Progress.Day) -> some View {
        switch day.status {
        case .complete:
            Image(systemName: "checkmark").font(.system(size: 11, weight: .black)).foregroundStyle(Theme.accent)
        case .missed:
            Image(systemName: "xmark").font(.system(size: 10, weight: .black)).foregroundStyle(Theme.flame)
        default:
            Color.clear
        }
    }

    private func help(_ day: Challenge.Progress.Day) -> String {
        var parts = ["Day \(day.number), \(dates.label(day.date, format: "EEEE d MMMM")), \(ProgressWords.stepStatus(day))."]
        if let badge = day.earnedBadge { parts.append("\(ProgressWords.badgeTitle(badge)) earned.") }
        if day.carriesNextBadge, let next = progress.nextBadge {
            parts.append("Your \(ProgressWords.badgeTitle(next.milestone)) can be earned here.")
        }
        return parts.joined(separator: " ")
    }
}

/// One of the nine streak badges: the picture in colour once earned, and before that its
/// flat grey shape on a lip with its number. The pictures share one canvas and stand on one
/// line, so nine drawn at one size line up.
struct BadgePicture: View {
    let milestone: Int
    let earned: Bool
    /// Moves the badge so its body, not its canvas, is centred: for a stop on the path.
    var centred = false

    /// The middle of each badge's body on its 448-pixel canvas (design/brand-art/README.md),
    /// and where its number reads best on the flat shape.
    private static let body: [Int: (centre: CGFloat, number: CGPoint)] = [
        1: (269, CGPoint(x: 224, y: 300)), 3: (278, CGPoint(x: 224, y: 310)), 7: (266, CGPoint(x: 224, y: 262)),
        14: (252, CGPoint(x: 224, y: 240)), 21: (271, CGPoint(x: 224, y: 310)), 30: (266, CGPoint(x: 224, y: 268)),
        45: (253, CGPoint(x: 224, y: 220)), 60: (254, CGPoint(x: 224, y: 290)), 75: (224, CGPoint(x: 206, y: 290)),
    ]

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let place = Self.body[milestone] ?? (224, CGPoint(x: 224, y: 224))
            let scale = size / 448
            let lip = max(2, size * 0.05)
            ZStack {
                if let image = BrandArt.image("Badge\(milestone)") {
                    if earned {
                        Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                    } else {
                        let shape = Image(nsImage: image).renderingMode(.template).resizable().interpolation(.high).scaledToFit()
                        shape.foregroundStyle(Theme.greyLip).offset(y: lip)
                        shape.foregroundStyle(Theme.grey)
                        number(size: size)
                            .offset(x: (place.number.x - 224) * scale, y: (place.number.y - 224) * scale)
                    }
                } else {
                    // No picture (a development run outside the source tree): a disc with the number.
                    Circle().fill(earned ? Theme.accent : Theme.grey).padding(size * 0.12)
                    number(size: size).foregroundStyle(earned ? Theme.onAccent : Theme.greyInk)
                }
            }
            .frame(width: size, height: size)
            .offset(y: centred ? (224 - place.centre) * scale : 0)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityHidden(true)
    }

    private func number(size: CGFloat) -> some View {
        Text("\(milestone)").font(.system(size: max(9, size * 0.2), weight: .heavy, design: .rounded)).monospacedDigit()
            .foregroundStyle(Theme.greyInk)
    }
}

/// The day after a missed one, said kindly: what slipped, and what is kept.
struct AfterMissNote: View {
    let miss: Challenge.Progress.AfterMiss

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(ProgressWords.afterMiss(miss)).font(Theme.Fonts.link).foregroundStyle(Theme.textPrimary)
            if let kept = ProgressWords.kept(miss) {
                Text(kept).font(Theme.Fonts.caption).foregroundStyle(Theme.textSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: Theme.Size.keyRadius, style: .continuous).fill(Theme.surface))
        .padding(.horizontal, Theme.Size.sectionHorizontal)
        .padding(.bottom, 12)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Water

/// The jug beside the day's count, the pour key, Undo and the custom pour.
struct WaterHero: View {
    @Bindable var model: TrackerModel
    var dayDone: DayDonePresenter?
    @State private var showingCustom = false
    @State private var customAmount = ""

    var body: some View {
        let ml = model.summary?.waterMillilitres ?? 0
        let water = model.summary?.targets.water ?? Challenge.Targets.standard.water
        let complete = model.summary?.waterComplete == true
        HStack(alignment: .bottom, spacing: 14) {
            JugActor(millilitres: ml, goal: water.goal, height: 176)
                .frame(width: 140)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(ml.formatted()).font(Theme.Fonts.count).tracking(Theme.Tracking.count).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text("ml").font(Theme.Fonts.countUnit)
                }
                .foregroundStyle(Theme.textPrimary)
                Text("of \(water.goal.formatted())\(complete ? " · goal reached" : "")")
                    .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(complete ? Theme.accent : Theme.textSecondary)
                    .padding(.top, 1)
                pour(water: water, ml: ml, complete: complete)
                    .padding(.top, 14)
                HStack(spacing: 10) {
                    Button("Undo") { model.undoWater() }
                        .buttonStyle(KeyStyle.plain(expands: true))
                        .disabled(!model.canUndo)
                        .accessibilityLabel("Undo latest water pour")
                        .help("Undo the most recent pour")
                    Button { customAmount = ""; showingCustom = true } label: {
                        Image(systemName: "ellipsis").font(.system(size: 17, weight: .heavy)).frame(width: 44)
                    }
                    .buttonStyle(KeyStyle(look: .plain, padding: 0))
                    .disabled(!model.canEdit)
                    .accessibilityLabel("Custom pour").help("Pour another amount…")
                    .popover(isPresented: $showingCustom) {
                        CustomPourView(amount: $customAmount, cancel: { showingCustom = false }, submit: submitCustom)
                    }
                }
                .padding(.top, 12)
            }
            .accessibilityElement(children: .contain)
        }
        .padding(.horizontal, Theme.Size.sectionHorizontal)
        .padding(.top, 14)
        .padding(.bottom, 4)
    }

    /// The accent key until the goal is met, then a quiet plain one. It pours the day's glass.
    @ViewBuilder
    private func pour(water: Challenge.WaterTarget, ml: Int, complete: Bool) -> some View {
        let height = Theme.Size.pill + Theme.Size.keyLip
        let label = Label("\(water.glass.formatted()) ml", systemImage: "plus")
        if complete {
            Button { model.addWater() } label: { label }
                .buttonStyle(KeyStyle.plain(height: height, expands: true))
                .disabled(!model.canEdit)
                .accessibilityLabel("Add \(water.glass) millilitres of water")
        } else {
            Button { dayDone?.lastPressed = .water; model.addWater() } label: { label }
                .buttonStyle(KeyStyle.primary(height: height))
                .disabled(!model.canEdit)
                .accessibilityLabel("Add \(water.glass) millilitres of water")
                .accessibilityHint(ProgressWords.count(Self.glassesLeft(water: water, millilitres: ml), "glass", "glasses") + " to go")
        }
    }

    /// Whole glasses still to pour before the day's goal is met.
    static func glassesLeft(water: Challenge.WaterTarget, millilitres: Int) -> Int {
        let left = max(0, water.goal - millilitres), glass = max(1, water.glass)
        return Int((Double(left) / Double(glass)).rounded(.up))
    }

    private func submitCustom() {
        model.addCustomWater(customAmount)
        if model.errorMessage == nil { showingCustom = false }
    }
}

/// "Next up: Water · 2 glasses to go".
struct NextUpLine: View {
    let progress: Challenge.Progress

    var body: some View {
        let words = ProgressWords.nextUp(progress)
        HStack(spacing: 4) {
            Text(words.lead)
            if let name = words.name { Text(name).fontWeight(.heavy).foregroundStyle(Theme.textPrimary) }
            if let detail = words.detail { Text("· \(detail)") }
        }
        .font(.system(size: 13, weight: .semibold)).monospacedDigit()
        .foregroundStyle(Theme.textSecondary)
        .lineLimit(1).minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Theme.Size.sectionHorizontal)
        .padding(.top, 8)
        .padding(.bottom, 14)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Goals

/// The day's five as round stops, named for the day's targets. An open goal is grey; a done
/// one is accent with a tick and a gloss; the next open one stands in the breathing ring.
/// Water pours a glass; the others toggle; diet cycles and has a context menu.
struct GoalStops: View {
    @Bindable var model: TrackerModel
    var dayDone: DayDonePresenter?

    /// Inside a fifth of the row, so a chosen name (up to 20 characters) scales down, then
    /// truncates; the tooltip and VoiceOver read it in full.
    static let labelWidth: CGFloat = 72

    private var closed: Bool { model.summary?.status == .missed }

    var body: some View {
        let targets = model.summary?.targets ?? .standard
        HStack(alignment: .top, spacing: 0) {
            water(targets.water).frame(maxWidth: .infinity)
            habit(.workout, targets).frame(maxWidth: .infinity)
            habit(.walk, targets).frame(maxWidth: .infinity)
            diet(targets.diet).frame(maxWidth: .infinity)
            habit(.bibleReading, targets).frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.top, 16)
        .padding(.bottom, 14)
    }

    private enum Mark { case open, done, missed }

    private func stop(_ goal: DayDonePresenter.Goal, _ symbol: String, label: String, mark: Mark) -> some View {
        VStack(spacing: 14) {
            Group {
                switch mark {
                case .done: Image(systemName: "checkmark").font(.system(size: 20, weight: .black))
                case .missed: Image(systemName: "xmark").font(.system(size: 19, weight: .black))
                case .open: Image(systemName: symbol).font(.system(size: 20, weight: .bold))
                }
            }
            .frame(width: Theme.Size.stop.width, height: Theme.Size.stop.height)
            .modifier(StopFace(look: mark == .done ? .accent : mark == .missed ? .missed : .grey, glossy: mark == .done))
            // The fifth goal swells, then tucks away, before the day-done scene wipes in.
            .scaleEffect(dayDone?.lastPressed == goal ? dayDone?.stopScale ?? 1 : 1)
            Eyebrow(text: label, color: mark == .open ? Theme.textTertiary : Theme.textSecondary,
                    font: Theme.Fonts.ringLabel, tracking: Theme.Tracking.ringLabel)
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: Self.labelWidth)
        }
    }

    private func water(_ target: Challenge.WaterTarget) -> some View {
        let ml = model.summary?.waterMillilitres ?? 0
        let complete = model.summary?.waterComplete == true
        return Button { if !complete { dayDone?.lastPressed = .water; model.addWater() } } label: {
            stop(.water, "drop.fill", label: "Water", mark: complete ? .done : closed ? .missed : .open)
        }
        .buttonStyle(PressingLabelStyle(strong: true))
        .disabled(!model.canEdit)
        .help("Water: \(ml.formatted()) of \(target.goal.formatted()) ml." + (complete ? "" : " Click to add a \(target.glass.formatted()) ml glass."))
        .accessibilityLabel("Water")
        .accessibilityValue("\(ml) of \(target.goal) millilitres")
        .accessibilityHint(complete ? "" : "Press to add \(target.glass) millilitres")
    }

    private func habit(_ habit: Challenge.Habit, _ targets: Challenge.Targets) -> some View {
        let slot = Goals.slot(habit), target = targets[slot]
        let complete = model.summary?.completedHabits.contains(habit) ?? false
        return Button { dayDone?.lastPressed = .slot(slot); model.toggle(habit) } label: {
            stop(.slot(slot), Goals.symbol(slot, target), label: target.name,
                 mark: complete ? .done : closed ? .missed : .open)
        }
        .buttonStyle(PressingLabelStyle(strong: true))
        .disabled(!model.canEdit)
        .accessibilityLabel(Goals.spoken(slot, target))
        .accessibilityValue(complete ? "Complete" : "Not complete")
        .accessibilityHint("Press to \(complete ? "undo" : "mark complete")")
        .help("\(target.name): \(Goals.detail(slot, target)). Click to \(complete ? "undo" : "complete").")
    }

    private func diet(_ target: Challenge.Target) -> some View {
        let state = model.summary?.diet ?? .pending
        return Button {
            dayDone?.lastPressed = .slot(.diet)
            model.setDiet(state == .pending ? .clean : state == .clean ? .missed : .pending)
        } label: {
            stop(.slot(.diet), "leaf.fill", label: target.name,
                 mark: state == .clean ? .done : state == .missed || closed ? .missed : .open)
        }
        .buttonStyle(PressingLabelStyle(strong: true))
        .disabled(!model.canEdit)
        .accessibilityLabel(Goals.dietLabel(target)).accessibilityValue(state.rawValue)
        .accessibilityHint("Press to cycle pending, clean and missed")
        .help("\(target.name): \(state.rawValue.capitalized). Click to cycle pending → clean → missed. Right-click to choose.")
        .contextMenu { DietMenu(model: model) }
    }
}

struct DietMenu: View {
    let model: TrackerModel

    var body: some View {
        ForEach([Challenge.DietState.pending, .clean, .missed], id: \.self) { value in
            Button(value.rawValue.capitalized) { model.setDiet(value) }.disabled(!model.canEdit)
        }
    }
}

// MARK: Water controls for a day card

/// −, the day's total, + the day's glass and ⋯ (custom pour): the compact row Journey's day
/// card uses to correct a day's water.
struct WaterControls: View {
    @Bindable var model: TrackerModel
    @State private var showingCustom = false
    @State private var customAmount = ""

    var body: some View {
        let ml = model.summary?.waterMillilitres ?? 0
        let water = model.summary?.targets.water ?? Challenge.Targets.standard.water
        let complete = model.summary?.waterComplete == true
        HStack(spacing: 10) {
            Button { model.undoWater() } label: { Image(systemName: "minus") }
                .buttonStyle(RoundKeyStyle(size: 40))
                .disabled(!model.canUndo).accessibilityLabel("Undo latest water pour")
                .help("Undo the most recent active pour on the selected day")
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "drop.fill").font(.system(size: 15)).foregroundStyle(complete ? Theme.accent : Theme.greyInk)
                Text(ml.formatted()).font(.system(size: 22, weight: .heavy, design: .rounded)).monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                Text("/ \(water.goal.formatted()) ml").font(Theme.Fonts.caption).foregroundStyle(Theme.textSecondary)
            }
            .lineLimit(1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(ml) of \(water.goal) millilitres")
            Spacer(minLength: 0)
            Button { model.addWater() } label: { Label(water.glass.formatted(), systemImage: "plus") }
                .buttonStyle(complete ? KeyStyle.plain(height: 40) : KeyStyle.primary(height: 40, expands: false))
                .disabled(!model.canEdit)
                .accessibilityLabel("Add \(water.glass) millilitres of water")
            Button { customAmount = ""; showingCustom = true } label: { Image(systemName: "ellipsis") }
                .buttonStyle(RoundKeyStyle(size: 40))
                .disabled(!model.canEdit)
                .accessibilityLabel("Custom pour").help("Custom pour…")
                .popover(isPresented: $showingCustom) {
                    CustomPourView(amount: $customAmount, cancel: { showingCustom = false }, submit: submitCustom)
                }
        }
    }

    private func submitCustom() {
        model.addCustomWater(customAmount)
        if model.errorMessage == nil { showingCustom = false }
    }
}

struct CustomPourView: View {
    @Binding var amount: String
    let cancel: () -> Void
    let submit: () -> Void
    @FocusState private var focus: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Custom pour", systemImage: "drop.fill").font(Theme.Fonts.appName)
                .foregroundStyle(Theme.textPrimary)
            InputField(symbol: "drop", placeholder: "Amount in ml", text: $amount, focus: $focus, equals: true, onSubmit: submit)
                .onAppear { focus = true }
            HStack {
                Button("Cancel", action: cancel).buttonStyle(KeyStyle.plain(height: 36))
                Spacer()
                Button(action: submit) { Label("Add", systemImage: "plus") }
                    .buttonStyle(KeyStyle.primary(height: 36, expands: false))
                    .keyboardShortcut(.defaultAction)
                    .disabled(Int(amount.trimmingCharacters(in: .whitespacesAndNewlines)).map { $0 > 0 } != true)
            }
        }.padding(16).frame(width: 260).trackerSurface().focusEffectDisabled()
    }
}
