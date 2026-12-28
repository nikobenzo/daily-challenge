import ChallengeCore
import ChallengeSyncKit
import Observation
import SwiftUI

/// How Today feels under the finger: the haptic for each thing the person does, and the jug's
/// small reaction when a goal closes. Every action on Today goes through `perform`, which looks at
/// the day before and after it, so a tap that saved nothing (a locked day, a failed save) is silent.
@MainActor @Observable
final class TodayFeel {
    /// What a tap did to the day.
    enum Kind: Equatable, Sendable {
        /// A goal closed: a tick, or the diet answered yes.
        case tick
        /// A tick taken back, or the diet answered "not today" or put back to "not yet".
        case untick
        /// More water.
        case pour
        /// Water taken back.
        case undo
        /// The last of the five closed.
        case dayComplete
    }

    /// One haptic to play. Every pulse is a new value, so two taps of a kind both play.
    struct Pulse: Equatable {
        let kind: Kind
        fileprivate let id: Int
    }

    /// The part of a day the haptics depend on.
    struct Snapshot: Equatable, Sendable {
        var water = 0
        var habits: Set<Challenge.Habit> = []
        var extras: Set<UUID> = []
        var diet = Challenge.DietState.pending
        var isComplete = false

        init(_ summary: Challenge.DailySummary?) {
            guard let summary else { return }
            water = summary.waterMillilitres
            habits = summary.completedHabits
            extras = summary.completedExtras
            diet = summary.diet
            isComplete = summary.isComplete
        }
    }

    private(set) var pulse: Pulse?
    /// A move for Today's jug, and the row (0 water … 4 reading) it glances at for a moment.
    private(set) var cue: JugCue?
    private(set) var lookingAtRow: Int?
    @ObservationIgnored private var count = 0
    @ObservationIgnored private var glance: Task<Void, Never>?

    /// Runs one action on the tracker and answers it with a haptic and, for a goal that closed,
    /// the jug's hop and glance. `row` is the goal's row: 0 water, 1 to 4 the others.
    func perform(on tracker: TrackerModel, row: Int? = nil, _ action: () -> Void) {
        let before = Snapshot(tracker.summary)
        action()
        guard tracker.errorMessage == nil,
              let kind = Self.kind(before: before, after: Snapshot(tracker.summary)) else { return }
        count += 1
        pulse = Pulse(kind: kind, id: count)
        // Water has the jug's own bounce and cheer; the day's last goal has "Day is done".
        if kind == .tick, let row { react(toRow: row) }
    }

    /// A hop, and a look toward the list for a moment.
    func react(toRow row: Int) {
        cue = JugCue(.bounce)
        lookingAtRow = row
        glance?.cancel()
        glance = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            self?.lookingAtRow = nil
        }
    }

    /// A move asked for by the screen itself (all extras done).
    func play(_ move: JugMove) { cue = JugCue(move) }

    /// What changed between two looks at the day, as the hand should feel it. Nil: nothing did.
    nonisolated static func kind(before: Snapshot, after: Snapshot) -> Kind? {
        guard before != after else { return nil }
        if after.isComplete, !before.isComplete { return .dayComplete }
        if after.water > before.water { return .pour }
        if after.water < before.water { return .undo }
        if after.habits.count > before.habits.count || after.extras.count > before.extras.count
            || (after.diet == .clean && before.diet != .clean) { return .tick }
        return .untick
    }

    /// The haptic of each kind: a firm tap for a tick, a softer one for a pour, a light one for
    /// anything taken back, and the success pattern, the strongest, when the day completes.
    nonisolated static func feedback(_ kind: Kind) -> SensoryFeedback {
        switch kind {
        case .tick: .impact(weight: .medium)
        case .pour: .impact(flexibility: .soft, intensity: 0.9)
        case .untick, .undo: .impact(weight: .light, intensity: 0.7)
        case .dayComplete: .success
        }
    }
}
