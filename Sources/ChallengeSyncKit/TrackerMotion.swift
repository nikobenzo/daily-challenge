import ChallengeCore
import Foundation

/// A finite presentation clock. No timer is needed outside this interval.
public struct WaterMotion: Equatable, Sendable {
    public static let duration: TimeInterval = 1.2
    public let from: Int
    public let to: Int
    public let started: Date
    public let initialLevel: Double
    /// The day's water goal: a full jug.
    public let goal: Int

    public init(from: Int, to: Int, started: Date, presentationLevel: Double? = nil, goal: Int = 4_000) {
        self.from = from
        self.to = to
        self.started = started
        self.goal = goal
        initialLevel = presentationLevel ?? Double(min(goal, from)) / Double(goal)
    }

    public func isActive(at date: Date, visible: Bool, reduceMotion: Bool) -> Bool {
        visible && !reduceMotion && date >= started && date < started.addingTimeInterval(Self.duration)
    }

    public func progress(at date: Date) -> Double {
        min(1, max(0, date.timeIntervalSince(started) / Self.duration))
    }

    public func level(at date: Date) -> Double {
        let p = min(1, progress(at: date) / 0.55)
        let eased = 1 - pow(1 - p, 3)
        let targetLevel = Double(min(goal, to)) / Double(goal)
        return initialLevel + (targetLevel - initialLevel) * eased
    }

    public func slosh(at date: Date) -> Double {
        let p = progress(at: date)
        return sin(p * .pi * 6) * pow(1 - p, 2) * 9
    }

    public var frameDates: [Date] { finiteFrames(started: started, duration: Self.duration) }
    public var spills: Bool { to > goal && to > from }
}

public enum CompletionCelebration: String, Codable, Sendable { case daily, milestone, extras }

/// Separate from synced history and backups. Observed completions are consumed even
/// on open/sync/import, so undo/recomplete cannot replay an existing achievement.
/// A failed/corrupt ledger suppresses effects rather than risking replay.
public struct CelebrationLedger {
    public let file: URL

    public init(file: URL) { self.file = file }

    /// Extras have their own key: ticking the last extra today celebrates once, even
    /// on a day the five were already complete, and never after undo and re-tick.
    public func observe(_ challenge: Challenge, challengeID: UUID, now: Date,
                        localCompletionDay: Date? = nil, localExtrasDay: Date? = nil) -> CompletionCelebration? {
        let today = challenge.calendar.startOfDay(for: now)
        // The store is published four times a sync and the ledger asked each time. With
        // nothing finished on this device just now there is nothing to celebrate, and when
        // the same history was already observed on this same day and the ledger's file is
        // still the file left then, every completion in it is already written down: the
        // answer is nil and the file would not be touched.
        let asked = Observed(challengeID: challengeID, today: today, calendar: challenge.calendar,
                             start: challenge.startDate, entries: challenge.allActivities, file: FileState(file))
        if localCompletionDay == nil, localExtrasDay == nil, Self.lastObserved(at: file) == asked { return nil }
        do {
            var seen: Set<String> = FileManager.default.fileExists(atPath: file.path)
                ? try JSONDecoder().decode(Set<String>.self, from: Data(contentsOf: file)) : []
            func key(_ kind: String, _ day: Date) -> String {
                "\(challengeID.uuidString)/\(kind)/\(day.timeIntervalSince1970)"
            }
            // One reading of the history answers for every day (`Challenge.Reading`).
            let reading = challenge.reading(asOf: now)
            Self.count(at: file)
            let completeDays = Set(challenge.allActivities.map(\.day)).filter {
                reading.summary(on: $0).isComplete
            }
            let milestones = reading.streaks.milestones
            let eligible = localCompletionDay == today && completeDays.contains(today)
            let daily = eligible && !seen.contains(key("day", today))
            let milestone = eligible && milestones.contains(today) && !seen.contains(key("milestone", today))
            let extrasDays = Set(challenge.allActivities.map(\.day)).filter {
                reading.summary(on: $0).allExtrasDone
            }
            let extras = localExtrasDay == today && extrasDays.contains(today) && !seen.contains(key("extras", today))
            let previous = seen
            completeDays.forEach { seen.insert(key("day", $0)) }
            milestones.forEach { seen.insert(key("milestone", $0)) }
            extrasDays.forEach { seen.insert(key("extras", $0)) }
            if seen != previous {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(seen).write(to: file, options: .atomic)
            }
            Self.remember(Observed(challengeID: asked.challengeID, today: today, calendar: asked.calendar, start: asked.start,
                                   entries: asked.entries, file: FileState(file)), at: file)
            return milestone ? .milestone : daily ? .daily : extras ? .extras : nil
        } catch {
            Self.remember(nil, at: file)
            return nil
        }
    }

    /// What the ledger at one path last observed in full, and the state its file was left in.
    private struct Observed: Equatable {
        let challengeID: UUID
        let today: Date
        let calendar: Calendar
        let start: Date
        let entries: [Challenge.Activity]
        let file: FileState?
    }

    /// Which file a path leads to and its state: the ledger is replaced whole when it gains a
    /// key, so an untouched file is still the same file with the same size and times.
    private struct FileState: Equatable {
        let device: dev_t
        let inode: ino_t
        let size: off_t
        let modified: [Int]
        let born: [Int]

        init?(_ file: URL) {
            var status = stat()
            guard stat(file.path, &status) == 0 else { return nil }
            device = status.st_dev
            inode = status.st_ino
            size = status.st_size
            modified = [status.st_mtimespec.tv_sec, status.st_mtimespec.tv_nsec]
            born = [status.st_birthtimespec.tv_sec, status.st_birthtimespec.tv_nsec]
        }
    }

    private static let lock = NSLock()
    private nonisolated(unsafe) static var observed: [String: Observed] = [:]
    private nonisolated(unsafe) static var counted: [String: Int] = [:]

    private static func lastObserved(at file: URL) -> Observed? { lock.withLock { observed[file.path] } }
    private static func remember(_ value: Observed?, at file: URL) { lock.withLock { observed[file.path] = value } }
    private static func count(at file: URL) { lock.withLock { counted[file.path, default: 0] += 1 } }
    /// How many times the ledger at this path read a history in full. Tests count it.
    static func fullObservations(at file: URL) -> Int { lock.withLock { counted[file.path] ?? 0 } }
}

public enum CompletionPresentation { case idle, highlight, animated }

public struct CelebrationEvent: Equatable, Sendable {
    public let id = UUID()
    public let kind: CompletionCelebration
    public let started: Date

    public init(kind: CompletionCelebration, started: Date) {
        self.kind = kind
        self.started = started
    }
    public var duration: TimeInterval { kind == .milestone ? 3 : 1.8 }
    public var frameDates: [Date] { finiteFrames(started: started, duration: duration) }

    public func presentation(at date: Date, visible: Bool, reduceMotion: Bool) -> CompletionPresentation {
        guard visible, date >= started, date < started.addingTimeInterval(duration) else { return .idle }
        return reduceMotion ? .highlight : .animated
    }
}

private func finiteFrames(started: Date, duration: TimeInterval) -> [Date] {
    (0...Int(duration * 30)).map { started.addingTimeInterval(Double($0) / 30) }
}

/// Only a finite task owns frame delivery. No SwiftUI display-link/timeline
/// scheduler survives settling; cancellation also prevents later frame writes.
@MainActor public func renderFiniteFrames(_ dates: [Date], update: (Date) -> Void) async throws {
    for date in dates {
        let delay = date.timeIntervalSinceNow
        guard delay > 0 else { continue } // skip missed frames, never catch up in a burst
        try await Task.sleep(for: .seconds(delay))
        try Task.checkCancellation()
        update(Date())
    }
}
