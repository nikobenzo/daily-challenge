import ChallengeCore
import Foundation

/// Where every day of the journey sits on the winding path: sections (the five stages, then the
/// days after day 75), each a few rows that are walked left to right, then right to left, and so
/// on down the screen. Pure numbers, so the shape of the map can be tested without drawing it.
struct JourneyMapLayout: Equatable {
    typealias Stage = Challenge.Progress.Stage

    struct Row: Equatable, Identifiable {
        /// The row's place in the whole map, from 0. Even rows are walked left to right.
        let id: Int
        /// The day numbers on the row, in the order they are walked.
        let days: [Int]
        var leftToRight: Bool { id.isMultiple(of: 2) }
        var anchor: String { "journey-row-\(id)" }

        /// The column a day stands in, counted from the left.
        func column(of day: Int, columns: Int) -> Int? {
            guard let index = days.firstIndex(of: day) else { return nil }
            return leftToRight ? index : columns - 1 - index
        }

        /// The day standing in a column, if any.
        func day(inColumn column: Int, columns: Int) -> Int? {
            let index = leftToRight ? column : columns - 1 - column
            return days.indices.contains(index) ? days[index] : nil
        }
    }

    struct Section: Equatable, Identifiable {
        enum Kind: Equatable {
            case stage(Stage)
            /// The days after day 75. `first` is day 76; when the history is long only the days
            /// from `shownFrom` are drawn, and the earlier ones are found in the calendar.
            case beyond(first: Int, shownFrom: Int)
        }

        let kind: Kind
        let rows: [Row]
        var id: Int { rows.first?.id ?? 0 }
        var anchor: String { "journey-heading-\(id)" }
        /// The first and last day drawn.
        var days: ClosedRange<Int> { (rows.first?.days.first ?? 1)...(rows.last?.days.last ?? 1) }
        /// The tone of the section: its stage's, and the Summit's for the days after day 75.
        var stage: Stage {
            if case .stage(let stage) = kind { return stage }
            return .summit
        }
    }

    /// The most days drawn after day 75. A longer history stays reachable through the calendar.
    static let beyondLimit = 70

    let columns: Int
    let sections: [Section]

    /// `total` is the number of days on the map: 75, or today's day number once it is past 75.
    init(days total: Int, columns: Int) {
        self.columns = max(1, columns)
        let length = Challenge.Progress.length
        var sections: [Section] = []
        var next = 0
        func rows(_ days: ClosedRange<Int>, perRow: Int) -> [Row] {
            stride(from: days.lowerBound, through: days.upperBound, by: perRow).map { first in
                defer { next += 1 }
                return Row(id: next, days: Array(first...min(first + perRow - 1, days.upperBound)))
            }
        }
        for stage in Stage.allCases {
            sections.append(Section(kind: .stage(stage), rows: rows(stage.days, perRow: self.columns)))
        }
        if total > length {
            let shownFrom = max(length + 1, total - Self.beyondLimit + 1)
            sections.append(Section(kind: .beyond(first: length + 1, shownFrom: shownFrom),
                                    rows: rows(shownFrom...total, perRow: self.columns)))
        }
        self.sections = sections
    }

    var rows: [Row] { sections.flatMap(\.rows) }

    /// The row a day stands on, if it is drawn.
    func row(of day: Int) -> Row? { rows.first { $0.days.contains(day) } }

    /// Open about three fifths of the way down the visible space, snapping the top edge to a
    /// whole row or stage heading. Never let that adjustment push today below the tab bar.
    func openingAnchor(day: Int, height: CGFloat, metrics: JourneyMapMetrics) -> String {
        guard let today = row(of: day) else { return "journey-map" }
        let space = max(0, height - metrics.headroom - metrics.rowHeight)
        if today.id == 0, columns > 3, space >= metrics.header + 160 {
            // Include the path/calendar switch when starting on the very first row.
            return "journey-map"
        }
        let ideal = space * 0.6
        var above: CGFloat = 0
        var anchor = today.anchor
        for row in rows.prefix(today.id + 1).reversed() {
            if row.id < today.id {
                guard above + metrics.rowHeight <= space, above + metrics.rowHeight / 2 <= ideal else { break }
                above += metrics.rowHeight
                anchor = row.anchor
            }
            if let section = sections.first(where: { $0.id == row.id }) {
                guard above + metrics.header <= space, above + metrics.header / 2 <= ideal else { break }
                above += metrics.header
                anchor = section.anchor
            }
        }
        return anchor
    }
}
