import ChallengeCore
import SwiftUI

/// The sizes of the map. The steps are drawings, so instead of growing a point at a time with
/// the text size the map has three sizes: five steps a row, four at the two largest ordinary
/// text sizes, and three large steps a row at the accessibility sizes.
struct JourneyMapMetrics: Equatable {
    let columns: Int
    /// From one row of steps to the next. Half of it is the radius of the turn between two rows.
    let rowHeight: CGFloat
    /// A step's centre below the top of its row.
    let centre: CGFloat
    let disc: CGFloat
    let todayDisc: CGFloat
    /// The square canvas of a badge picture on a step.
    let badge: CGFloat
    let stroke: CGFloat
    /// The day numbers under the steps, and the small words of a stage's heading.
    let label: CGFloat
    /// The stage's name.
    let title: CGFloat
    let header: CGFloat
    /// The width of the jug standing on today, and the room its row leaves for it above.
    let jug: CGFloat
    let headroom: CGFloat

    var radius: CGFloat { rowHeight / 2 }

    static func forTextSize(_ size: DynamicTypeSize) -> JourneyMapMetrics {
        if size.isAccessibilitySize {
            return JourneyMapMetrics(columns: 3, rowHeight: 132, centre: 44, disc: 68, todayDisc: 80, badge: 96, stroke: 12,
                                     label: 24, title: 30, header: 112, jug: 92, headroom: 72)
        }
        if size >= .xxLarge {
            return JourneyMapMetrics(columns: 4, rowHeight: 104, centre: 36, disc: 54, todayDisc: 64, badge: 78, stroke: 11,
                                     label: 19, title: 26, header: 92, jug: 74, headroom: 58)
        }
        return JourneyMapMetrics(columns: 5, rowHeight: 88, centre: 30, disc: 44, todayDisc: 54, badge: 64, stroke: 10,
                                 label: 15, title: 22, header: 78, jug: 70, headroom: 56)
    }
}

/// The 75 days as one winding path, in the five stages, each with its name and its tone. Every
/// day is a step: finished (filled, with a tick), missed (a hollow ring), today (the accent,
/// larger, with the jug on it) or to come. The steps that earn a badge carry its picture. After
/// day 75 the path runs on with the days since.
struct JourneyMap: View {
    let progress: Challenge.Progress
    /// The picture of the jug that stands on today (`JugFill3`, `JugHappy`…).
    let jug: String
    /// Opens a day up to today.
    let open: (Challenge.Progress.Day) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let _ = noteUpdate("JourneyMap")
        let metrics = JourneyMapMetrics.forTextSize(typeSize)
        let layout = JourneyMapLayout(days: progress.days.count, columns: metrics.columns)
        let plan = JourneyBadgePlan(progress)
        let rows = layout.rows
        let todayRow = layout.row(of: progress.day)?.id
        // The first row of each section, by row id: the heading that stands above it.
        let headings = Dictionary(uniqueKeysWithValues: layout.sections.map { ($0.id, $0) })
        let stages = Dictionary(uniqueKeysWithValues: layout.sections.flatMap { section in section.rows.map { ($0.id, section.stage) } })
        // The turn into a stage's first row still belongs to the stage before: the tone changes
        // under the first step of the new stage, not half way down a line.
        let before = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, stages[$0.id - 1] ?? stages[$0.id] ?? .spark) })
        VStack(spacing: 0) {
            ForEach(rows) { row in
                let top = row.id == todayRow ? metrics.headroom : 0
                let headerAbove = headings[row.id] == nil ? 0 : metrics.header
                let entry: CGFloat? = row.id == 0 ? nil : metrics.rowHeight + headerAbove + top
                let exit: CGFloat? = row.id == rows.count - 1 ? nil
                    : metrics.rowHeight + (headings[row.id + 1] == nil ? 0 : metrics.header) + (row.id + 1 == todayRow ? metrics.headroom : 0)
                if let section = headings[row.id] {
                    JourneyStageHeader(section: section, progress: progress, metrics: metrics, linkStage: before[row.id] ?? .spark,
                                       link: entry.map { JourneyLink(leftToRight: row.leftToRight, drop: $0, above: metrics.rowHeight - metrics.centre) })
                        .equatable()
                        .id(section.anchor)
                }
                JourneyMapRow(row: row, stage: stages[row.id] ?? .summit, entryStage: before[row.id] ?? .spark, progress: progress,
                              plan: plan, metrics: metrics, top: top, entry: entry, exit: exit, jug: jug, open: open)
                    .id(row.anchor)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Your path")
    }
}

/// The same days with the same jug are the same map: what opening a day does never changes.
extension JourneyMap: Equatable {
    nonisolated static func == (old: JourneyMap, new: JourneyMap) -> Bool {
        old.progress == new.progress && old.jug == new.jug
    }
}

/// The turn that joins a row to the one below it, as the heading between two sections draws its
/// share of it: which side it is on, how far it drops, and how far above the heading it begins.
struct JourneyLink: Equatable {
    /// The row below is walked left to right, so the turn is at the left edge.
    let leftToRight: Bool
    /// From the centre of the last step above to the centre of the first step below.
    let drop: CGFloat
    /// From the centre of the last step above down to the top of the view that draws this.
    let above: CGFloat
}

// MARK: The path

/// The line of the path inside one row, in the row's own space (the map's width plus the screen
/// margins, because the turns swing out into the margins).
struct JourneyTrack: Shape {
    enum Part: Equatable {
        /// The turn coming in from the row above.
        case entry
        /// The straight line between two columns.
        case run(from: Int, to: Int)
        /// The turn going out to the row below.
        case exit
    }

    let parts: [Part]
    let columns: Int
    let leftToRight: Bool
    /// The y of the row's steps.
    let y: CGFloat
    let radius: CGFloat
    /// How far the turn in drops from the step above to this row's steps, and the turn out from
    /// this row's steps to the next row's.
    let entryDrop: CGFloat
    let exitDrop: CGFloat
    /// The screen margin on each side of the map inside `rect`.
    var margin: CGFloat = Brand.Metric.margin

    func path(in rect: CGRect) -> Path {
        let cell = (rect.width - 2 * margin) / CGFloat(columns)
        func x(_ column: Int) -> CGFloat { rect.minX + margin + cell * (CGFloat(column) + 0.5) }
        let first = leftToRight ? 0 : columns - 1, last = leftToRight ? columns - 1 : 0
        var path = Path()
        for part in parts {
            switch part {
            case .entry:
                // The row is entered at its first column, from the side the row above ended on.
                Self.turn(&path, x: x(first), outward: leftToRight ? -1 : 1, from: y - entryDrop, to: y, radius: radius)
            case .run(let from, let to):
                path.move(to: CGPoint(x: x(from), y: y))
                path.addLine(to: CGPoint(x: x(to), y: y))
            case .exit:
                Self.turn(&path, x: x(last), outward: leftToRight ? 1 : -1, from: y, to: y + exitDrop, radius: radius)
            }
        }
        return path
    }

    /// From a step, a quarter turn outward, straight down, and a quarter turn back in to the
    /// step below. With `to - from` twice the radius it is a half circle.
    static func turn(_ path: inout Path, x: CGFloat, outward: CGFloat, from: CGFloat, to: CGFloat, radius: CGFloat) {
        let edge = x + outward * radius
        path.move(to: CGPoint(x: x, y: from))
        path.addArc(tangent1End: CGPoint(x: edge, y: from), tangent2End: CGPoint(x: edge, y: from + radius), radius: radius)
        path.addLine(to: CGPoint(x: edge, y: to - radius))
        path.addArc(tangent1End: CGPoint(x: edge, y: to), tangent2End: CGPoint(x: x, y: to), radius: radius)
    }
}

/// Cuts a row's share of the path at the row's top and bottom only: the turns swing out past
/// its sides, into the screen margins.
struct JourneyRowClip: Shape {
    func path(in rect: CGRect) -> Path {
        Path(rect.insetBy(dx: -Brand.Metric.margin, dy: 0))
    }
}

// MARK: A row

struct JourneyMapRow: View {
    let row: JourneyMapLayout.Row
    let stage: Challenge.Progress.Stage
    /// The stage of the row above, whose tone the turn into this row keeps.
    let entryStage: Challenge.Progress.Stage
    let progress: Challenge.Progress
    let plan: JourneyBadgePlan
    let metrics: JourneyMapMetrics
    /// Room above the steps: the jug's, on today's row.
    let top: CGFloat
    /// The drop of the turn in from the row above and out to the row below; nil at the ends.
    let entry: CGFloat?
    let exit: CGFloat?
    let jug: String
    let open: (Challenge.Progress.Day) -> Void

    var body: some View {
        let _ = noteUpdate("JourneyMapRow")
        let columns = metrics.columns
        ZStack(alignment: .top) {
            track
                .padding(.horizontal, -Brand.Metric.margin)
                .clipShape(JourneyRowClip())
            HStack(spacing: 0) {
                ForEach(0..<columns, id: \.self) { column in
                    if let number = row.day(inColumn: column, columns: columns), progress.days.indices.contains(number - 1) {
                        let day = progress.days[number - 1]
                        JourneyStep(day: day, mark: plan.marks[number], stage: stage, metrics: metrics,
                                    jug: day.isToday ? jug : nil) { open(day) }
                            // A tick changes today's step; the other seventy-four are left alone.
                            .equatable()
                            // VoiceOver walks the days in order, also on a row drawn right to left.
                            .accessibilitySortPriority(Double(row.days.count - (row.days.firstIndex(of: number) ?? 0)))
                    } else {
                        Color.clear.frame(maxWidth: .infinity).frame(height: metrics.rowHeight)
                            .accessibilityHidden(true)
                    }
                }
            }
            .padding(.top, top)
        }
        .frame(height: top + metrics.rowHeight)
        .accessibilityElement(children: .contain)
    }

    /// How far the path has been walked on this row: all of it, none of it, or up to today's step.
    private enum Walked { case all, none, upTo(column: Int) }

    private var walked: Walked {
        guard progress.day >= 1, let first = row.days.first, let last = row.days.last, first <= progress.day else { return .none }
        if let column = row.column(of: progress.day, columns: metrics.columns) { return .upTo(column: column) }
        return last < progress.day ? .all : .none
    }

    private var track: some View {
        let columns = metrics.columns
        let first = row.leftToRight ? 0 : columns - 1
        // The line runs on to the edge when another row follows, so a short last row of a stage
        // still joins the next stage; the very last row ends at its last step.
        let end = exit != nil ? (row.leftToRight ? columns - 1 : 0) : (row.column(of: row.days[row.days.count - 1], columns: columns) ?? first)
        let ahead: [JourneyTrack.Part] = [.run(from: first, to: end)] + (exit != nil ? [.exit] : [])
        let walkedParts: [JourneyTrack.Part]
        let entered: Bool
        switch walked {
        case .all: walkedParts = ahead; entered = true
        case .none: walkedParts = []; entered = false
        case .upTo(let column): walkedParts = [.run(from: first, to: column)]; entered = true
        }
        let style = StrokeStyle(lineWidth: metrics.stroke, lineCap: .round, lineJoin: .round)
        func shape(_ parts: [JourneyTrack.Part]) -> JourneyTrack {
            JourneyTrack(parts: parts, columns: columns, leftToRight: row.leftToRight, y: top + metrics.centre,
                         radius: metrics.radius, entryDrop: entry ?? 0, exitDrop: exit ?? 0)
        }
        return ZStack {
            if entry != nil {
                shape([.entry]).stroke(entered ? JourneyTone.strong(entryStage) : JourneyTone.faint(entryStage), style: style)
            }
            shape(ahead).stroke(JourneyTone.faint(stage), style: style)
            if !walkedParts.isEmpty { shape(walkedParts).stroke(JourneyTone.strong(stage), style: style) }
        }
        .accessibilityHidden(true)
    }
}

// MARK: A stage's heading

/// The name of a stage above its rows, with its days, and the path passing it at the edge on its
/// way down from the stage before.
struct JourneyStageHeader: View {
    let section: JourneyMapLayout.Section
    let progress: Challenge.Progress
    let metrics: JourneyMapMetrics
    /// The stage the path comes down from, whose tone it keeps past this heading.
    let linkStage: Challenge.Progress.Stage
    /// Nil above the first stage, where the path begins.
    let link: JourneyLink?

    var body: some View {
        let _ = noteUpdate("JourneyStageHeader")
        let stage = section.stage
        let current = isCurrent
        ZStack {
            if let link {
                // The same turn the rows above and below draw, placed in this heading's space.
                JourneyTrack(parts: [.entry], columns: metrics.columns, leftToRight: link.leftToRight,
                             y: link.drop - link.above, radius: metrics.radius, entryDrop: link.drop, exitDrop: 0)
                    .stroke(reached ? JourneyTone.strong(linkStage) : JourneyTone.faint(linkStage),
                            style: StrokeStyle(lineWidth: metrics.stroke, lineCap: .round, lineJoin: .round))
                    .padding(.horizontal, -Brand.Metric.margin)
                    .clipShape(JourneyRowClip())
                    .accessibilityHidden(true)
            }
            Group {
                if current {
                    // "You are here" in words while the heading still fits beside it, else as a pin.
                    ViewThatFits(in: .horizontal) {
                        heading(stage, here: Text("You are here").font(.system(size: metrics.label, weight: .bold)))
                        heading(stage, here: Image(systemName: "mappin").font(.system(size: metrics.label, weight: .heavy)))
                    }
                } else {
                    heading(stage, here: EmptyView())
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
        }
        .frame(height: metrics.header)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([spoken, current ? "you are here" : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("journey-stage-\(section.id)")
    }

    private func heading(_ stage: Challenge.Progress.Stage, here: some View) -> some View {
        HStack(spacing: 12) {
            Capsule(style: .circular).fill(JourneyTone.strong(stage))
                .frame(width: 8, height: metrics.title + metrics.label + 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(small).font(.system(size: metrics.label, weight: .bold)).foregroundStyle(Brand.textSecondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Text(name).font(.system(size: metrics.title, weight: .bold)).tracking(-0.3).foregroundStyle(Brand.text)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            if !(here is EmptyView) {
                here
                    .foregroundStyle(Brand.onAccentSoft)
                    .lineLimit(1)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule(style: .circular).fill(Brand.accentSoft))
                    .fixedSize()
            }
        }
    }

    private var name: String {
        if case .stage(let stage) = section.kind { return JourneyWords.stageName(stage) }
        return "Beyond day \(Challenge.Progress.length)"
    }

    private var small: String {
        switch section.kind {
        case .stage(let stage): "Stage \(stage.index) · \(JourneyWords.stageDays(stage))"
        // Short enough to sit beside "You are here"; the spoken label says the rest.
        case .beyond(let first, let shownFrom):
            shownFrom > first ? "The latest \(JourneyMapLayout.beyondLimit) days" : "Days \(first) to \(section.days.upperBound)"
        }
    }

    private var spoken: String {
        switch section.kind {
        case .stage(let stage):
            "Stage \(stage.index) of \(Challenge.Progress.Stage.allCases.count), \(JourneyWords.stageName(stage)), \(JourneyWords.stageDays(stage).lowercased())"
        case .beyond(let first, let shownFrom):
            shownFrom > first
                ? "\(name), days \(shownFrom) to \(section.days.upperBound), earlier days are in the calendar"
                : "\(name), days \(first) to \(section.days.upperBound), still counting"
        }
    }

    /// Today is in this section.
    private var isCurrent: Bool {
        switch section.kind {
        case .stage(let stage): !progress.isPastLength && progress.day >= 1 && progress.stage == stage
        case .beyond: progress.isPastLength
        }
    }

    /// The path has been walked into this section.
    private var reached: Bool { progress.day >= section.days.lowerBound }
}

extension JourneyStageHeader: Equatable {
    nonisolated static func == (old: JourneyStageHeader, new: JourneyStageHeader) -> Bool {
        old.section == new.section && old.progress == new.progress && old.metrics == new.metrics
            && old.linkStage == new.linkStage && old.link == new.link
    }
}

// MARK: A step

/// One day on the path: its mark, with its day number under it. A day up to today is a button
/// that opens it; a day to come only says what it is.
struct JourneyStep: View {
    let day: Challenge.Progress.Day
    let mark: JourneyBadgePlan.Mark?
    let stage: Challenge.Progress.Stage
    let metrics: JourneyMapMetrics
    /// The jug's picture, on today's step.
    let jug: String?
    let open: () -> Void

    var body: some View {
        let _ = noteUpdate("JourneyStep")
        let label = JourneyWords.stepLabel(day, mark: mark)
        if day.status == .future || day.status == .outsideChallenge {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
                .accessibilityIdentifier("journey-day-\(day.number)")
        } else {
            Button(action: open) { content.contentShape(Rectangle()) }
                .buttonStyle(QuietButtonStyle())
                .accessibilityLabel(label)
                .accessibilityHint("Opens this day")
                .accessibilityIdentifier("journey-day-\(day.number)")
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            ZStack { picture }
                .frame(height: metrics.centre * 2)
            Text(day.isToday ? "Today" : "\(day.number)")
                .font(.system(size: metrics.label, weight: .bold)).monospacedDigit()
                .foregroundStyle(day.isToday ? Brand.accent : day.status == .future ? Brand.textSecondary : Brand.text)
                .lineLimit(1)
                .frame(height: metrics.rowHeight - metrics.centre * 2, alignment: .top)
        }
        .frame(maxWidth: .infinity)
        .frame(height: metrics.rowHeight)
    }

    @ViewBuilder private var picture: some View {
        if day.isToday {
            today
        } else if let mark {
            switch mark {
            case .earned(let milestone):
                JourneyBadgeArt(milestone: milestone, earned: true, size: metrics.badge, centred: true)
            case .next(let milestone, _):
                JourneyBadgeArt(milestone: milestone, earned: false, size: metrics.badge, tint: Brand.accentSoft,
                                numberTint: Brand.onAccentSoft, centred: true, numberSize: metrics.label)
            case .later(let milestone, _):
                JourneyBadgeArt(milestone: milestone, earned: false, size: metrics.badge, tint: JourneyTone.shape(stage),
                                numberTint: JourneyTone.onShape(stage), centred: true, numberSize: metrics.label)
            }
        } else {
            switch day.status {
            case .complete:
                Circle().fill(JourneyTone.strong(stage)).frame(width: metrics.disc, height: metrics.disc)
                Image(systemName: "checkmark").font(.system(size: metrics.disc * 0.42, weight: .heavy))
                    .foregroundStyle(JourneyTone.onStrong(stage))
            case .missed, .inProgress:
                // Hollow and quiet: the ground shows through, so the path seems to pause here.
                Circle().fill(Brand.ground).frame(width: metrics.disc, height: metrics.disc)
                Circle().strokeBorder(Brand.outline, lineWidth: 2.5).frame(width: metrics.disc, height: metrics.disc)
            case .future, .outsideChallenge:
                Circle().fill(Brand.ground).frame(width: metrics.disc, height: metrics.disc)
                Circle().fill(JourneyTone.faint(stage)).frame(width: metrics.disc, height: metrics.disc)
            }
        }
    }

    /// Today: the accent disc with the day number, the jug standing on it, and, when a badge is
    /// earned or can be earned today, that badge small at its corner.
    private var today: some View {
        let disc = metrics.todayDisc
        let jugHeight = metrics.jug * 780 / 604
        return ZStack {
            Circle().fill(Brand.accent).frame(width: disc, height: disc)
            Text("\(day.number)").font(.system(size: disc * 0.4, weight: .heavy)).monospacedDigit()
                .foregroundStyle(Brand.onAccent)
                .minimumScaleFactor(0.6).lineLimit(1)
                .frame(width: disc - 10)
                .offset(y: disc * 0.08)
            if let jug {
                // The boots stand a little inside the top of the disc (the picture's floor is
                // 2.5% above its lower edge).
                Image(jug).resizable().interpolation(.high).scaledToFit()
                    .frame(width: metrics.jug, height: jugHeight)
                    .offset(y: -(disc / 2 + jugHeight / 2) + disc * 0.17 + jugHeight * 0.025)
                    .accessibilityHidden(true)
            }
            if let mark {
                Group {
                    switch mark {
                    case .earned(let milestone):
                        JourneyBadgeArt(milestone: milestone, earned: true, size: disc * 0.62, centred: true)
                    case .next(let milestone, _), .later(let milestone, _):
                        JourneyBadgeArt(milestone: milestone, earned: false, size: disc * 0.62, tint: Brand.accentSoft,
                                        numberTint: .clear, centred: true)
                    }
                }
                // Hung on the rim, clear of the number and of the label below.
                .offset(x: disc * 0.6, y: disc * 0.2)
            }
        }
    }
}

/// Everything a step draws and says; `open` opens the same day however often it is made again.
extension JourneyStep: Equatable {
    nonisolated static func == (old: JourneyStep, new: JourneyStep) -> Bool {
        old.day == new.day && old.mark == new.mark && old.stage == new.stage && old.metrics == new.metrics
            && old.jug == new.jug
    }
}
