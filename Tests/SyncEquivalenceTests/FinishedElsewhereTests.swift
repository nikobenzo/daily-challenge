import ChallengeCore
import ChallengeSyncKit
import Foundation
import ReferenceCore
import ReferenceSyncKit
import Testing

// An independent reviewer's story for the celebration ledger, taken in as written: a day that
// arrives finished from another device, is undone here and finished again here, and a next day
// finished here, undone and finished again, with syncs that bring nothing all the way through.
// Today's code and the frozen copy of c419efb must celebrate the same days, once.

@MainActor private func todayFinishedElsewhere(_ story: Story) -> [Step] {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = story.zone
    let today = calendar.startOfDay(for: story.opening)
    var rng = Random(4_242)
    var moment = today.addingTimeInterval(3_600)
    func entry(_ action: ActionSpec) -> Step {
        moment = moment.addingTimeInterval(61.5)
        return .remote(ActivitySpec(id: rng.uuid(), day: today, recordedAt: moment, action: action, undone: nil, deviceID: "mac"))
    }
    return (0..<9).map { _ in entry(.pour(450)) } + ["workout", "walk", "bibleReading"].map { entry(.habit($0, true)) } + [entry(.diet("clean"))]
}

@Test(arguments: AccessKind.allCases) @MainActor func aDayFinishedThroughSyncThenUndoneAndFinishedAgainCelebratesAsBefore(access: AccessKind) async {
    var story = Story(seed: 900, length: 0)
    let quiet: [Step] = [.sync(force: true, .none), .sync(force: true, .none)]
    story.steps = [.tap(.start), .sync(force: true, .none), .tap(.start), .sync(force: true, .none)]
        + todayFinishedElsewhere(story)
        // The day arrives finished: seen, written down, never celebrated.
        + quiet
        // Undone here, and finished again here, with quiet syncs before, between and after.
        + [.tap(.undo)] + quiet + [.tap(.glass)] + quiet
        + [.tap(.habit("walk")), .sync(force: true, .none), .tap(.habit("walk"))] + quiet
        // The next day is finished here: that one is celebrated, once.
        + [.wait(86_400), .tap(.refresh)] + quiet
        + (0..<9).map { _ in Step.tap(.glass) } + quiet
        + ["workout", "walk", "bibleReading"].map { .tap(.habit($0)) } + quiet + [.tap(.diet("clean"))] + quiet
        // And undone and finished again: not twice.
        + [.tap(.diet("missed")), .sync(force: true, .none), .tap(.diet("clean"))] + quiet
        + [.tap(.reload)] + quiet + [.leaveAndReturn] + quiet
    let worlds = await tell(story, access: access, label: "a day finished elsewhere, \(access)")
    defer { worlds.old.cleanUp(); worlds.new.cleanUp() }
    // The story did what it is about: one day celebrated here, and that was the second day.
    #expect(worlds.old.seen.contains { $0.hasPrefix("celebration: daily") }, "no day was celebrated by the reference")
    #expect(worlds.new.seen.contains { $0.hasPrefix("celebration: daily") }, "no day was celebrated by today's code")
    #expect(worlds.new.seen.filter { $0.hasPrefix("celebration: ") } == worlds.old.seen.filter { $0.hasPrefix("celebration: ") })
}
