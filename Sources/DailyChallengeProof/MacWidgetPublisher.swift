import ChallengeCore
import ChallengeSyncKit
import Foundation
import MacWidgetData
import Observation
import WidgetKit

/// The app remains the only history writer. The extension only receives presentation data.
@MainActor
final class MacWidgetPublisher {
    private let directory: URL
    private let tracker: TrackerModel
    private let auth: ProofModel
    private let appearance: AppAppearance
    private let reload: () -> Void
    private var previous: MacWidgetSnapshot?

    init(directory: URL, tracker: TrackerModel, auth: ProofModel, appearance: AppAppearance,
         reload: @escaping () -> Void = { WidgetCenter.shared.reloadTimelines(ofKind: MacWidgetSnapshot.kind) }) {
        self.directory = directory; self.tracker = tracker; self.auth = auth
        self.appearance = appearance; self.reload = reload
        // Invalidate synchronously on account changes, before another account loads.
        auth.account.onSessionChange { [weak self] _ in self?.clear() }
        clear()
        update()
    }

    private func clear() {
        // An empty atomic snapshot replaces prior private content, including after relaunch.
        let empty = MacWidgetSnapshot(colorHex: nil, appearance: "system", days: [])
        do { try empty.write(to: directory); previous = empty }
        catch {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(MacWidgetSnapshot.filename))
            previous = nil
        }
        reload()
    }

    private func update() {
        let snapshot = withObservationTracking {
            Self.snapshot(challenge: auth.ownerID == tracker.ownerID ? tracker.challenge : nil,
                          now: tracker.now, color: appearance.customColor, appearance: appearance.preference)
        } onChange: { [weak self] in
            Task { @MainActor in self?.update() }
        }
        guard snapshot != previous else { return }
        do {
            try snapshot.write(to: directory)
            previous = snapshot
            reload()
        } catch {
            // Do not leave yesterday's or a previous account's data after a failed publication.
            clear()
        }
    }

    static func snapshot(challenge: Challenge?, now: Date, color: AppColor?,
                         appearance: AppearancePreference) -> MacWidgetSnapshot {
        guard let challenge else {
            return MacWidgetSnapshot(colorHex: color?.hex, appearance: appearance.rawValue, days: [])
        }
        let calendar = Challenge.calendar(for: challenge.timeZone)
        let today = calendar.startOfDay(for: now)
        // Future entries reset at actual challenge-zone midnights, including DST.
        // They contain scheduled extras, never today's ticks or water.
        let days = (0..<8).compactMap { offset -> MacWidgetSnapshot.Day? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: today),
                  let end = calendar.date(byAdding: .day, value: 1, to: date),
                  date >= challenge.startDate else { return nil }
            let summary = challenge.summary(on: date, asOf: max(now, date))
            let targets = summary.targets
            let requirements: [MacWidgetSnapshot.Item] = [
                .init(id: "water", title: "Water", done: summary.waterComplete),
                .init(id: "workout", title: targets.workout.name, done: summary.completedHabits.contains(.workout)),
                .init(id: "walk", title: targets.walk.name, done: summary.completedHabits.contains(.walk)),
                .init(id: "diet", title: targets.diet.name, done: summary.diet == .clean),
                .init(id: "reading", title: targets.bibleReading.name, done: summary.completedHabits.contains(.bibleReading))
            ]
            return .init(start: date, end: end,
                         number: (calendar.dateComponents([.day], from: challenge.startDate, to: date).day ?? 0) + 1,
                         water: summary.waterMillilitres, goal: targets.water.goal, requirements: requirements,
                         extras: summary.extras.map {
                             .init(id: $0.id.uuidString, title: $0.title,
                                   done: summary.completedExtras.contains($0.id), late: summary.isLate($0))
                         })
        }
        return MacWidgetSnapshot(colorHex: color?.hex, appearance: appearance.rawValue, days: days)
    }
}
