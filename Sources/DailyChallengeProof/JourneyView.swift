import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// Journey's three views of the same history.
enum JourneyMode: String, CaseIterable { case path = "Path", calendar = "Calendar", badges = "Badges" }

/// Journey: the 75 days as a path of stops in five stages, the month calendar with a day's
/// card and its activity (where corrections are made), and the badges. One fixed height,
/// shared with Me, so switching between them never resizes the slab.
struct JourneyView: View {
    @Bindable var model: TrackerModel
    @Binding var mode: JourneyMode
    /// Today's stop on the path leads back to Today.
    var showToday: () -> Void = {}

    var body: some View {
        // Read once per update and handed down.
        let progress = model.challenge?.progress(asOf: model.now)
        VStack(spacing: 0) {
            header
            switch mode {
            case .path:
                if let progress {
                    JourneyStanding(progress: progress)
                    HairlineDivider()
                    JourneyPath(model: model, progress: progress, open: open)
                }
            case .calendar:
                HairlineDivider()
                HistoryTrackerView(model: model)
            case .badges:
                HairlineDivider()
                if let progress { JourneyBadges(progress: progress, dates: model.dates) }
            }
        }
        .frame(height: Theme.Size.wideSectionHeight, alignment: .top)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Journey").font(Theme.Fonts.display).tracking(Theme.Tracking.display)
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                ForEach(JourneyMode.allCases, id: \.self) { value in
                    Button(value.rawValue) { mode = value }
                        .buttonStyle(KeyStyle.choice(value == mode))
                        .accessibilityAddTraits(value == mode ? [.isSelected, .isButton] : .isButton)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("View")
        }
        .padding(.horizontal, Theme.Size.sectionHorizontal)
        .frame(height: Theme.Size.headerHeight)
    }

    /// A stop pressed on the path: today goes to Today, an earlier day opens in the calendar.
    private func open(_ day: Challenge.Progress.Day) {
        if day.isToday { return showToday() }
        mode = .calendar
        model.selectHistoryDay(day.date)
    }
}

// MARK: Standing

/// Level and drops as a tube: how far into the level, and what is left of it.
struct JourneyStanding: View {
    let progress: Challenge.Progress

    var body: some View {
        let level = progress.level
        HStack(spacing: 12) {
            Text("Level \(level.number)").font(Theme.Fonts.link).foregroundStyle(Theme.textPrimary)
                .lineLimit(1).fixedSize()
            TubeBar(value: Double(level.dropsIntoLevel) / Double(max(1, level.dropsForLevel)))
            Text(ProgressWords.dropsLeft(level)).font(Theme.Fonts.caption).monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1).fixedSize()
        }
        .padding(.horizontal, Theme.Size.sectionHorizontal)
        .padding(.bottom, 14)
        .help("\(ProgressWords.count(progress.drops, "drop", "drops")) so far: one for every goal met, and five more for a finished day. A missed day takes none away.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Level \(level.number), \(ProgressWords.count(progress.drops, "drop", "drops")). \(ProgressWords.dropsLeft(level)).")
    }
}

// MARK: Path

/// Where the next badges stand on the path: the days they were earned on, and the earliest
/// days the ones to come can be.
struct JourneyBadgePlan {
    enum Mark: Equatable {
        case earned(Int)
        case locked(Int, daysLeft: Int)
    }

    let marks: [Int: Mark]

    init(_ progress: Challenge.Progress) {
        var marks: [Int: Mark] = [:]
        for badge in progress.badges { marks[badge.day] = .earned(badge.milestone) }
        if let next = progress.nextBadge {
            marks[next.day] = .locked(next.milestone, daysLeft: next.daysLeft)
            for milestone in Challenge.Progress.milestones where milestone > next.milestone {
                let gap = milestone - next.milestone
                marks[next.day + gap] = .locked(milestone, daysLeft: next.daysLeft + gap)
            }
        }
        self.marks = marks
    }
}

/// The stages, one under the other, each a banner over its days winding left and right.
/// It opens on the stage today is in.
struct JourneyPath: View {
    let model: TrackerModel
    let progress: Challenge.Progress
    let open: (Challenge.Progress.Day) -> Void

    var body: some View {
        let plan = JourneyBadgePlan(progress)
        let blocks = Self.blocks(progress)
        let current = blocks.last { $0.days.contains { $0.isToday } }?.id ?? blocks.first?.id
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(blocks) { block in
                        StageBanner(block: block, today: max(progress.day, 1))
                            .padding(.horizontal, Theme.Size.sectionHorizontal)
                            .padding(.top, 14)
                            .id(block.id)
                        StagePath(model: model, progress: progress, days: block.days, plan: plan, open: open)
                    }
                }
                .padding(.bottom, 16)
            }
            .scrollIndicators(.automatic)
            .onAppear { if let current { proxy.scrollTo(current, anchor: .top) } }
        }
    }

    struct Block: Identifiable {
        let id: Int
        /// Nil for the days after day 75.
        let stage: Challenge.Progress.Stage?
        let days: [Challenge.Progress.Day]
    }

    /// The five stages' days, and after day 75 one more block for the days beyond.
    static func blocks(_ progress: Challenge.Progress) -> [Block] {
        var blocks = Challenge.Progress.Stage.allCases.map { stage in
            Block(id: stage.index, stage: stage, days: progress.days.filter { stage.days.contains($0.number) })
        }
        let beyond = progress.days.filter { $0.number > Challenge.Progress.length }
        if !beyond.isEmpty { blocks.append(Block(id: 6, stage: nil, days: beyond)) }
        return blocks
    }
}

/// A stage's banner: a solid block in the accent once the stage is reached, grey before.
struct StageBanner: View {
    let block: JourneyPath.Block
    let today: Int

    var body: some View {
        let reached = (block.days.first?.number ?? .max) <= today
        let done = block.days.filter { $0.status == .complete }.count
        let face = reached ? Theme.accent : Theme.grey
        let lip = reached ? Theme.accentLip : Theme.greyLip
        let ink = reached ? Theme.onAccent : Theme.greyInk
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 1) {
                Eyebrow(text: block.stage.map(ProgressWords.stageLine) ?? "After day 75", color: ink.opacity(0.82))
                Text(block.stage.map(ProgressWords.stageName) ?? "Beyond").font(.system(size: 20, weight: .heavy))
                    .foregroundStyle(ink)
            }
            .padding(.horizontal, 16)
            Spacer(minLength: 8)
            lip.frame(width: Theme.Size.rule)
            Group {
                if !reached {
                    Image(systemName: "lock.fill").font(.system(size: 15, weight: .bold))
                } else if done == block.days.count {
                    Image(systemName: "checkmark").font(.system(size: 17, weight: .black))
                } else {
                    Text("\(done)/\(block.days.count)").font(.system(size: 15, weight: .heavy, design: .rounded)).monospacedDigit()
                }
            }
            .foregroundStyle(ink)
            .frame(width: 72)
        }
        .frame(height: 58)
        .background(shape.fill(face))
        .padding(.bottom, Theme.Size.keyLip)
        .background(alignment: .bottom) { shape.fill(lip).padding(.top, Theme.Size.keyLip) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(block.stage.map { "\(ProgressWords.stageLine($0)), \(ProgressWords.stageName($0))" } ?? "After day 75"), "
                            + (reached ? "\(done) of \(block.days.count) days finished" : "not reached yet"))
        .accessibilityAddTraits(.isHeader)
    }
}

/// One stage's days: five to a row, winding left then right, joined by one track that is
/// coloured as far as today. Today's stop carries the pulse and the jug stands on it.
struct StagePath: View {
    let model: TrackerModel
    let progress: Challenge.Progress
    let days: [Challenge.Progress.Day]
    let plan: JourneyBadgePlan
    let open: (Challenge.Progress.Day) -> Void

    nonisolated static let columns = 5
    nonisolated static let rowHeight: CGFloat = 80
    nonisolated static let inset: CGFloat = 46
    /// Room above today's row for the jug standing on its stop.
    nonisolated static let actorRoom: CGFloat = 46
    nonisolated static let actorHeight: CGFloat = 74

    var body: some View {
        let layout = Layout(days: days, width: Theme.Size.panelWidth)
        ZStack(alignment: .topLeading) {
            track(layout)
            ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                stop(day).position(layout.points[index])
            }
            if let index = days.firstIndex(where: \.isToday) {
                let summary = model.challenge?.summary(on: model.today, asOf: model.now)
                JugActor(millilitres: summary?.waterMillilitres ?? 0,
                         goal: summary?.targets.water.goal ?? Challenge.Targets.standard.water.goal,
                         height: Self.actorHeight, floor: false, wavesOnClick: false)
                    .allowsHitTesting(false)
                    .position(x: layout.points[index].x,
                              y: layout.points[index].y - Theme.Size.pathStop.height / 2 - Self.actorHeight / 2 + 4)
            }
        }
        .frame(width: Theme.Size.panelWidth, height: layout.height, alignment: .topLeading)
    }

    /// Where each day's stop stands. Rows run left to right, then right to left.
    struct Layout {
        var points: [CGPoint] = []
        var height: CGFloat = 0

        init(days: [Challenge.Progress.Day], width: CGFloat) {
            let step = (width - 2 * StagePath.inset) / CGFloat(StagePath.columns - 1)
            var y: CGFloat = 46
            for start in stride(from: 0, to: days.count, by: StagePath.columns) {
                let row = Array(days[start..<min(start + StagePath.columns, days.count)])
                if row.contains(where: \.isToday) { y += StagePath.actorRoom }
                let reversed = (start / StagePath.columns) % 2 == 1
                for column in row.indices {
                    let slot = reversed ? StagePath.columns - 1 - column : column
                    points.append(CGPoint(x: StagePath.inset + CGFloat(slot) * step, y: y))
                }
                y += StagePath.rowHeight
            }
            height = y - StagePath.rowHeight + 46
        }
    }

    /// The track between neighbouring stops: straight along a row, a bend at its end.
    private func track(_ layout: Layout) -> some View {
        let walked = progress.day
        return Canvas { context, _ in
            for index in days.indices.dropLast() {
                let from = layout.points[index], to = layout.points[index + 1]
                var path = Path()
                path.move(to: from)
                if abs(from.y - to.y) < 1 {
                    path.addLine(to: to)
                } else {
                    let bulge: CGFloat = from.x > Theme.Size.panelWidth / 2 ? 44 : -44
                    path.addCurve(to: to, control1: CGPoint(x: from.x + bulge, y: from.y), control2: CGPoint(x: to.x + bulge, y: to.y))
                }
                context.stroke(path, with: .color(days[index + 1].number <= walked ? Theme.soft : Theme.grey),
                               style: StrokeStyle(lineWidth: 10, lineCap: .round))
            }
        }
        .frame(width: Theme.Size.panelWidth, height: layout.height)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func stop(_ day: Challenge.Progress.Day) -> some View {
        let reachable = day.status == .complete || day.status == .missed || day.isToday
        let mark = plan.marks[day.number]
        Button { open(day) } label: {
            switch mark {
            case .earned(let milestone):
                BadgePicture(milestone: milestone, earned: true, centred: true).frame(width: 60, height: 60)
            case .locked(let milestone, _) where !day.isToday:
                BadgePicture(milestone: milestone, earned: false, centred: true).frame(width: 60, height: 60)
            default:
                face(day)
            }
        }
        .buttonStyle(PressingLabelStyle(strong: true))
        .disabled(!reachable)
        .help(label(day, mark) + (day.isToday ? " Click to go to Today." : reachable ? " Click to open the day." : ""))
        .accessibilityLabel(label(day, mark))
    }

    private func face(_ day: Challenge.Progress.Day) -> some View {
        let done = day.status == .complete
        let look: ToyLook = done || day.isToday ? .accent : day.status == .missed ? .missed : .grey
        return Group {
            if done {
                Image(systemName: "checkmark").font(.system(size: 17, weight: .black))
            } else {
                Text("\(day.number)").font(.system(size: 15, weight: .heavy, design: .rounded)).monospacedDigit()
            }
        }
        .frame(width: Theme.Size.pathStop.width, height: Theme.Size.pathStop.height)
        .modifier(StopFace(look: look, glossy: done, lip: Theme.Size.pathLip))
        .background {
            if day.isToday && !done { PulseRing(outline: .stop(lip: Theme.Size.pathLip), done: day.requirementsMet, of: 5) }
        }
        // The face sits on its lip; keep the stop's middle on the track.
        .offset(y: Theme.Size.pathLip / 2)
    }

    private func label(_ day: Challenge.Progress.Day, _ mark: JourneyBadgePlan.Mark?) -> String {
        var parts = ["Day \(day.number)", model.dates.label(day.date, format: "EEE d MMM"), ProgressWords.stepStatus(day)]
        switch mark {
        case .earned(let milestone): parts.append("\(ProgressWords.badgeTitle(milestone)) earned")
        case .locked(let milestone, let daysLeft):
            parts += [ProgressWords.badgeTitle(milestone), "\(ProgressWords.days(daysLeft)) to go"]
        case nil: break
        }
        return parts.joined(separator: ", ") + "."
    }
}

// MARK: Badges

/// Three numbers and the shelf of badges: the nine streak badges, and the Comeback badge
/// once a day has been missed.
struct JourneyBadges: View {
    let progress: Challenge.Progress
    let dates: ChallengeDates

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    stat("\(progress.completeDays)", progress.completeDays == 1 ? "Finished day" : "Finished days")
                    Theme.separator.frame(width: Theme.Size.rule, height: 34)
                    stat("\(progress.bestStreak)", "Best streak")
                    Theme.separator.frame(width: Theme.Size.rule, height: 34)
                    stat("\(progress.drops.formatted())", progress.drops == 1 ? "Drop" : "Drops")
                }
                .padding(.vertical, 16)
                HairlineDivider()
                if let next = progress.nextBadge {
                    Text(ProgressWords.nextBadge(next)).font(Theme.Fonts.link).foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Theme.Size.sectionHorizontal)
                        .padding(.top, 14)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 14) {
                    ForEach(Challenge.Progress.milestones, id: \.self) { milestone in streak(milestone) }
                    if progress.comeback != .unavailable { comeback }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
            }
        }
        .scrollIndicators(.automatic)
    }

    private func stat(_ value: String, _ name: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(Theme.Fonts.streak).monospacedDigit().foregroundStyle(Theme.textPrimary)
            Eyebrow(text: name, font: Theme.Fonts.ringLabel, tracking: Theme.Tracking.ringLabel)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func streak(_ milestone: Int) -> some View {
        let earned = progress.badges.first { $0.milestone == milestone }
        let next = progress.nextBadge.flatMap { $0.milestone == milestone ? $0 : nil }
        let caption = earned.map { "Day \($0.day) · \(dates.label($0.date, format: "d MMM"))" }
            ?? next.map { $0.daysLeft == 0 ? "Finish today" : "\(ProgressWords.days($0.daysLeft)) to go" }
            ?? ProgressWords.badgeNeed(milestone)
        return cell(title: milestone == 1 ? "1 day" : "\(milestone) days", caption: caption, earned: earned != nil) {
            BadgePicture(milestone: milestone, earned: earned != nil)
        }
        .help(ProgressWords.badgeLabel(milestone, in: progress, dates: dates))
        .accessibilityLabel(ProgressWords.badgeLabel(milestone, in: progress, dates: dates))
    }

    private var comeback: some View {
        let earned = if case .earned = progress.comeback { true } else { false }
        return cell(title: "Comeback", caption: ProgressWords.comebackLine(progress.comeback, dates: dates), earned: earned) {
            // The Comeback badge has no picture: a stop that turned round.
            Image(systemName: "arrow.uturn.up").font(.system(size: 26, weight: .black))
                .frame(width: 68, height: 55)
                .modifier(StopFace(look: earned ? .accent : .grey, glossy: earned))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .help("\(ProgressWords.comebackTitle): three finished days in a row after a missed day.")
        .accessibilityLabel("\(ProgressWords.comebackTitle), \(earned ? "earned" : "not yet earned"), \(ProgressWords.comebackLine(progress.comeback, dates: dates))")
    }

    private func cell<Art: View>(title: String, caption: String, earned: Bool, @ViewBuilder art: () -> Art) -> some View {
        VStack(spacing: 3) {
            art().frame(width: 92, height: 92)
            Text(title).font(Theme.Fonts.link).foregroundStyle(earned ? Theme.textPrimary : Theme.textSecondary)
            Text(caption).font(.system(size: 11, weight: .semibold)).monospacedDigit()
                .foregroundStyle(earned ? Theme.textSecondary : Theme.textTertiary)
                .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
    }
}
