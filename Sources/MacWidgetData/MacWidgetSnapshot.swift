import Foundation

/// Presentation only: no account identifiers, credentials, history or writable queue.
public struct MacWidgetSnapshot: Codable, Equatable, Sendable {
    public static let group = "L644Y3WX5T.app.daily-challenge.mac"
    public static let kind = "DailyChallengeMacToday"
    public static let filename = "mac-widget.json"
    public var version = 1
    public var colorHex: Int?
    public var appearance: String
    public var days: [Day]

    public struct Item: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var done: Bool
        public var late: Bool
        public init(id: String, title: String, done: Bool, late: Bool = false) {
            self.id = id; self.title = title; self.done = done; self.late = late
        }
    }
    public struct Day: Codable, Equatable, Sendable {
        public var start: Date
        public var end: Date
        public var number: Int
        public var water: Int
        public var goal: Int
        public var requirements: [Item]
        public var extras: [Item]
        public init(start: Date, end: Date, number: Int, water: Int, goal: Int,
                    requirements: [Item], extras: [Item]) {
            self.start = start; self.end = end; self.number = number
            self.water = water; self.goal = goal; self.requirements = requirements; self.extras = extras
        }
    }
    public init(colorHex: Int?, appearance: String, days: [Day]) {
        self.colorHex = colorHex; self.appearance = appearance; self.days = days
    }
    public func day(at date: Date) -> Day? {
        guard version == 1 else { return nil }
        return days.first { $0.start <= date && date < $0.end }
    }
    public static func read(from directory: URL) -> Self? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(filename)),
              let snapshot = try? JSONDecoder().decode(Self.self, from: data),
              snapshot.version == 1 else { return nil }
        return snapshot
    }
    public func write(to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: directory.appendingPathComponent(Self.filename), options: .atomic)
    }
}
