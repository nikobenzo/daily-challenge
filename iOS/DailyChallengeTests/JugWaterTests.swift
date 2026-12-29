import Darwin
import Foundation
import simd
import Testing
@testable import Daily_Challenge

// The jug's water: where the level stands for a day's water, what runs over past the goal, how the
// surface moves, and what the jug costs while nothing moves. All of it runs without drawing; the
// stage's side (hidden, low power, the loaded model) is in JugStageTests.

private func bundledMoves() throws -> JugClipLibrary {
    let url = Bundle.main.url(forResource: "JugClips", withExtension: "bin")
        ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("DailyChallenge/Jug/JugClips.bin")
    return try JugClipLibrary(data: Data(contentsOf: url))
}

/// Runs the director at 60 frames a second, writing into one frame as the app does.
private func run(_ director: inout JugDirector, seconds: Float, each: (JugDirector, JugDirector.Frame) -> Void = { _, _ in }) {
    var frame = JugDirector.Frame(joints: director.library.rest)
    for _ in 0..<Int((seconds * 60).rounded()) {
        director.advance(by: 1.0 / 60, into: &frame)
        each(director, frame)
    }
}

/// The level a day's water stands at once everything has settled, in metres above the glass's floor
/// along the glass's own axis. Nil: no water is drawn.
private func settledHeight(_ moves: JugClipLibrary, millilitres: Int, goal: Int) throws -> Float? {
    var director = try #require(JugDirector(library: moves, progress: JugDirector.progress(millilitres: millilitres, goal: goal)))
    director.reduceMotion = true
    let frame = director.advance(by: 0)
    guard !frame.water.isEmpty else { return nil }
    let level = moves.water.height(share: director.fill)
    // What is drawn is that level: the surface crosses the glass's axis there, to a hair (a full jug
    // is held just under the rim's lowest point as the idling glass lies).
    #expect(abs(frame.water.height / frame.water.normal.y - level) < 6e-4, "\(millilitres) of \(goal)")
    return level - moves.water.floor
}

/// The glass standing as it was built: turned by the skeleton's root alone.
private func upright(_ moves: JugClipLibrary) -> simd_float3x3 {
    JugDirector.turn(JugDirector.place(moves.rest, along: Array(moves.water.chain.prefix(1))))
}

/// Today's jug: the height of its slot in points (`TodayWaterHero.jugHeight`).
private let todayHeight: CGFloat = 194

// MARK: A truthful level

@Test func theLevelIsWhereThatShareOfTheGlassReallyStands() throws {
    let vessel = try bundledMoves().water
    #expect(vessel.height(share: 0) == vessel.floor)
    #expect(vessel.height(share: 1) == vessel.brim)
    #expect(vessel.height(share: -1) == vessel.floor && vessel.height(share: 2) == vessel.brim)
    // The inside of the belly is a ball whose lowest point is the floor, and a ball's volume below a
    // height is known. The table has to agree with it up to where the neck begins (88% of what the
    // jug holds; 741.381 ml at the model's size, by the model's build).
    let radius = -vessel.floor
    let capacity: Float = 741.381e-6
    func ball(below height: Float) -> Float {
        let depth = height + radius
        return .pi * depth * depth * (3 * radius - depth) / 3
    }
    for share in stride(from: Float(0.02), through: 0.86, by: 0.02) {
        let height = vessel.height(share: share)
        let real = ball(below: height) / capacity
        #expect(abs(real - share) < 0.003, "share \(share) stands at \(height), where the ball holds \(real)")
        #expect(abs(vessel.share(height: height) - share) < 1e-4)
    }
    // Strictly rising, all the way.
    var last = vessel.floor
    for step in 1...1_000 {
        let height = vessel.height(share: Float(step) / 1_000)
        #expect(height > last, "step \(step)")
        last = height
    }
    // In a ball the level is not the share: four fifths of the water stand lower than four fifths
    // of the height, which is what the old straight line got wrong.
    let fourFifths = (vessel.height(share: 0.7875) - vessel.floor) / (vessel.brim - vessel.floor)
    #expect(abs(fourFifths - 0.729) < 0.005)
}

@Test func emptyAtNothingFullAtTheGoalAndStrictlyRisingInBetweenForAnyGoalAndGlass() throws {
    let moves = try bundledMoves()
    let full = moves.water.brim - moves.water.floor
    for goal in [1_000, 1_500, 2_000, 3_000, 4_000, 5_000] {
        #expect(try settledHeight(moves, millilitres: 0, goal: goal) == nil, "goal \(goal)")
        for glass in [150, 200, 250, 330, 450, 500, 750] {
            var last: Float = 0
            var millilitres = glass
            while millilitres < goal {
                let height = try #require(try settledHeight(moves, millilitres: millilitres, goal: goal))
                #expect(height > last, "\(millilitres) of \(goal)")
                #expect(height < full, "\(millilitres) of \(goal)")
                last = height
                millilitres += glass
            }
            // The goal is the brim, exactly, and so is anything beyond it.
            #expect(try settledHeight(moves, millilitres: goal, goal: goal) == full, "goal \(goal)")
            #expect(try settledHeight(moves, millilitres: millilitres, goal: goal) == full, "goal \(goal)")
            #expect(try settledHeight(moves, millilitres: goal * 3, goal: goal) == full, "goal \(goal)")
        }
    }
    // The same share of any goal stands at the same height.
    let half = try settledHeight(moves, millilitres: 2_000, goal: 4_000)
    #expect(try settledHeight(moves, millilitres: 500, goal: 1_000) == half)
    #expect(try settledHeight(moves, millilitres: 2_500, goal: 5_000) == half)
}

@Test func everyGlassOfADayIsPlainToSeeAtTodaysSize() throws {
    let moves = try bundledMoves()
    let points = Float(JugStage.pointsPerMetre(height: todayHeight))
    // The standard day: 450 ml glasses toward 4,000 ml. Each one raises the level by 6 points or
    // more (the smallest is about 7.5, just under half full where the belly is widest).
    var rises: [Float] = []
    var last: Float = 0
    for millilitres in stride(from: 450, through: 3_600, by: 450) + [4_000] {
        let height = try #require(try settledHeight(moves, millilitres: millilitres, goal: 4_000)) * points
        rises.append(height - last)
        last = height
    }
    #expect(rises.count == 9)
    #expect(try #require(rises.dropLast().min()) > 6, "\(rises)")
    // The last glass is the smaller one (400 ml), and it still shows: the neck is narrow.
    #expect(try #require(rises.last) > 6, "\(rises)")
    // A full jug is 96 points of water at this size, where the old one stopped at 68.
    #expect(abs(last - 96) < 1.5)
    // Personal goals and glasses: any glass of a twelfth of the goal or more shows as 4 points or more.
    for goal in [1_000, 2_000, 3_000, 4_000, 5_000] {
        for glass in [goal / 12, goal / 8, goal / 5] {
            var before: Float = 0
            var millilitres = glass
            while millilitres <= goal {
                let height = try #require(try settledHeight(moves, millilitres: millilitres, goal: goal)) * points
                #expect(height - before > 4, "\(millilitres) of \(goal) in glasses of \(glass)")
                before = height
                millilitres += glass
            }
        }
    }
}

// MARK: Overflow

/// What a day's water does to the jug over the seconds after it changed.
private struct Outcome {
    /// How many separate times water was in the air.
    var spills = 0
    /// The most pieces in the air at once, and the seconds from the change to the last of them.
    var pieces = 0
    var lastSeen: Float = 0
    var move = ""
    var fill: Float = 0
    var isOver = false
}

private func outcome(_ director: inout JugDirector, from old: Int, to new: Int, goal: Int = 4_000,
                     seconds: Float = 5) -> Outcome {
    var result = Outcome()
    director.waterChanged(from: old, to: new, goal: goal)
    result.move = director.currentMove
    var flying = false
    var time: Float = 0
    run(&director, seconds: seconds) { _, frame in
        time += 1.0 / 60
        let count = frame.spill.count { $0.radius > 0 }
        if count > 0, !flying { result.spills += 1 }
        flying = count > 0
        result.pieces = max(result.pieces, count)
        if count > 0 { result.lastSeen = time }
    }
    result.fill = director.fill
    result.isOver = director.isOver
    return result
}

@Test func theGlassThatPassesTheGoalFillsTheJugAndTheRestRunsOverOnceForEveryGlass() throws {
    let moves = try bundledMoves()
    var director = try #require(JugDirector(library: moves, progress: 3_800.0 / 4_000))
    #expect(!director.isSpilling)
    // 3,800 + 450: the jug cheers, fills to the brim, and the 250 ml that do not fit run over.
    director.waterChanged(from: 3_800, to: 4_250, goal: 4_000)
    #expect(director.isSpilling)
    var crossing = try #require(JugDirector(library: moves, progress: 3_800.0 / 4_000))
    let first = outcome(&crossing, from: 3_800, to: 4_250)
    #expect(first.move == JugDirector.goalMove)
    #expect(first.spills == 1)
    #expect(first.fill == 1 && first.isOver)
    #expect(!crossing.isSpilling)
    // Every further glass spills again, once, with the bounce.
    for glass in 1...3 {
        let more = outcome(&crossing, from: 3_800 + glass * 450, to: 4_250 + glass * 450)
        #expect(more.move == JugDirector.glassMove)
        #expect(more.spills == 1, "glass \(glass)")
        #expect(more.pieces > 0 && more.pieces <= JugSpill.pieces)
        #expect(more.fill == 1 && more.isOver)
        // Gone within two seconds of the glass.
        #expect(more.lastSeen < 2, "glass \(glass): \(more.lastSeen)")
    }
    // The water leaves at the lip and ends on the floor by the boots: never below it.
    var watched = try #require(JugDirector(library: moves, progress: 1))
    watched.waterChanged(from: 4_000, to: 4_450, goal: 4_000)
    var highest: Float = 0, lowest = Float.infinity, farthest: Float = 0
    run(&watched, seconds: 3) { _, frame in
        for piece in frame.spill where piece.radius > 0 {
            highest = max(highest, piece.position.z)
            lowest = min(lowest, piece.position.z)
            farthest = min(farthest, piece.position.x)
        }
    }
    // From the drop that hangs at the lip (the tip is 0.187 m up, the drop reaches down to 0.16).
    #expect(highest > 0.15 && highest < 0.19)
    #expect(lowest >= 0 && lowest < 0.004)
    // Out past the tip of the lip (x = -0.071), and not out of the picture (the drawn area ends at -0.132).
    #expect(farthest < -0.075 && farthest > -0.125)
    // A puddle is left where it fell, and stays while the day is over its goal.
    var frame = JugDirector.Frame(joints: moves.rest)
    watched.advance(by: 1.0 / 60, into: &frame)
    #expect(frame.puddleSize == 1)
    #expect(frame.puddle.z == 0 && frame.puddle.x < -0.075 && frame.puddle.x > -0.11 && abs(frame.puddle.y) < 0.01)
    watched.waterChanged(from: 4_450, to: 3_550, goal: 4_000)
    run(&watched, seconds: 3)
    watched.advance(by: 1.0 / 60, into: &frame)
    #expect(frame.puddleSize == 0)
    // A jug that only just reached its goal has none.
    var exact = try #require(JugDirector(library: moves, progress: 0.9))
    exact.waterChanged(from: 3_600, to: 4_000, goal: 4_000)
    run(&exact, seconds: 4) { _, now in #expect(now.puddleSize == 0) }
}

@Test func landingExactlyOnTheGoalSpillsNothing() throws {
    let moves = try bundledMoves()
    var director = try #require(JugDirector(library: moves, progress: 3_550.0 / 4_000))
    let exact = outcome(&director, from: 3_550, to: 4_000)
    #expect(exact.move == JugDirector.goalMove)
    #expect(exact.spills == 0 && exact.pieces == 0)
    #expect(exact.fill == 1)
    #expect(!exact.isOver)
    // Other goals and glasses that land on the line.
    for (goal, glass) in [(2_000, 500), (3_000, 750), (5_000, 250)] {
        var other = try #require(JugDirector(library: moves, progress: Float(goal - glass) / Float(goal)))
        let landed = outcome(&other, from: goal - glass, to: goal, goal: goal)
        #expect(landed.spills == 0 && landed.fill == 1 && !landed.isOver, "goal \(goal)")
    }
}

@Test func takingWaterBackNeverSpillsAndTheJugStaysFullUntilTheDayIsBelowItsGoal() throws {
    let moves = try bundledMoves()
    var director = try #require(JugDirector(library: moves, progress: 4_900.0 / 4_000))
    #expect(director.fill == 1 && director.isOver)
    // Two glasses over; one taken back: still over, still full, nothing in the air, no move.
    let back = outcome(&director, from: 4_900, to: 4_450)
    #expect(back.spills == 0 && back.move == JugDirector.idle)
    #expect(back.fill == 1 && back.isOver)
    let again = outcome(&director, from: 4_450, to: 4_000)
    #expect(again.spills == 0 && again.fill == 1 && !again.isOver)
    // Below the goal the level falls.
    let below = outcome(&director, from: 4_000, to: 3_550)
    #expect(below.spills == 0 && below.move == JugDirector.idle)
    #expect(below.fill == 3_550.0 / 4_000)
    // An undo that arrives while water is still in the air starts no second spill.
    var busy = try #require(JugDirector(library: moves, progress: 1))
    busy.waterChanged(from: 4_000, to: 4_450, goal: 4_000)
    run(&busy, seconds: 0.5)
    #expect(busy.isSpilling)
    let undone = outcome(&busy, from: 4_450, to: 4_000)
    #expect(undone.spills <= 1 && undone.fill == 1 && !undone.isOver)
}

@Test func aLittleOverSpillsALittleAndAWholeGlassOverSpillsTheLot() throws {
    let moves = try bundledMoves()
    var little = try #require(JugDirector(library: moves, progress: 3_950.0 / 4_000))
    var whole = try #require(JugDirector(library: moves, progress: 1))
    let few = outcome(&little, from: 3_950, to: 4_050)
    let many = outcome(&whole, from: 4_000, to: 4_450)
    #expect(few.spills == 1 && many.spills == 1)
    #expect(few.pieces >= 2 && few.pieces < many.pieces)
    #expect(many.pieces <= JugSpill.pieces)
    // Bounded: a fixed few pieces, each for a fixed time.
    #expect(JugSpill.pieces == 8)
    #expect(JugSpill.longest <= 2)
    #expect(JugDirector.glassSpillDelay + JugSpill.longest <= 2)
}

@Test func withReducedMotionOrSavingPowerNoWaterFliesAndTheLevelIsThereAtOnceOrAlmost() throws {
    let moves = try bundledMoves()
    var reduced = try #require(JugDirector(library: moves, progress: 3_800.0 / 4_000))
    reduced.reduceMotion = true
    reduced.waterChanged(from: 3_800, to: 4_250, goal: 4_000)
    // At once: before any time has passed.
    #expect(reduced.fill == 1 && reduced.isOver && !reduced.isSpilling)
    let still = outcome(&reduced, from: 4_250, to: 4_700)
    #expect(still.spills == 0 && still.move == JugDirector.idle && still.fill == 1)

    var saving = try #require(JugDirector(library: moves, progress: 3_350.0 / 4_000))
    saving.saving = true
    saving.waterChanged(from: 3_350, to: 3_800, goal: 4_000)
    #expect(saving.currentMove == JugDirector.idle)
    // A very short ease: there within a third of a second.
    run(&saving, seconds: 0.33)
    #expect(saving.fill == 3_800.0 / 4_000)
    let over = outcome(&saving, from: 3_800, to: 4_250)
    #expect(over.spills == 0 && over.move == JugDirector.idle && over.fill == 1 && over.isOver)
}

// MARK: Water that behaves like water

@Test func theSurfaceStaysLevelWithTheGroundHoweverTheGlassTurns() throws {
    let moves = try bundledMoves()
    let vessel = moves.water
    let side = JugDirector.side(of: moves)
    let water = JugWaterMotion(share: 0.6)
    for degrees in stride(from: Float(-50), through: 50, by: 12.5) {
        for axis in [SIMD3<Float>(0, 1, 0), SIMD3<Float>(1, 0, 0), simd_normalize(SIMD3<Float>(1, 1, 0))] {
            // The glass as built, then tipped about a level axis.
            let turn = simd_float3x3(simd_quatf(angle: degrees * .pi / 180, axis: axis)) * upright(moves)
            let surface = water.surface(in: vessel, turn: turn, side: side)
            // Back in the skeleton's space the surface faces straight up.
            let facing = turn * surface.normal
            #expect(simd_distance(facing, vessel.up) < 1e-4, "\(degrees) degrees about \(axis)")
            // And it never stands above the rim's lowest point as the glass lies now.
            #expect(surface.height <= vessel.rimHeight(along: surface.normal) - vessel.clearance + 1e-6)
        }
    }
    // Standing upright the level is the table's.
    let standing = water.surface(in: vessel, turn: upright(moves), side: side)
    #expect(abs(standing.height - vessel.height(share: 0.6)) < 1e-6)
    #expect(simd_distance(standing.normal, SIMD3(0, 1, 0)) < 1e-5)
}

@Test func theWaterSloshesWhenTheJugMovesAndIsStillAgainWithinTwoSeconds() throws {
    let moves = try bundledMoves()
    for move in [JugDirector.glassMove, JugDirector.goalMove, JugDirector.tapMove, "Jump"] {
        var director = try #require(JugDirector(library: moves, progress: 0.5))
        run(&director, seconds: 0.5)
        let clip = try #require(moves.clips[move])
        director.play(move)
        var steepest: Float = 0
        run(&director, seconds: moves.duration(of: clip)) { _, frame in
            // The lean shows as the surface's direction leaving the glass's own up.
            let turn = JugDirector.turn(frame.vessel)
            steepest = max(steepest, acos(min(1, simd_dot(turn * frame.water.normal, moves.water.up))))
        }
        #expect(steepest > 0.02, "\(move) leaves the water flat")
        #expect(steepest <= JugWaterMotion.steepest + 1e-4, "\(move)")
        // The move is over; within two seconds the water lies still and the jug only idles.
        var last = JugDirector.Pace.lively
        run(&director, seconds: 2.2) { now, _ in last = now.pace }
        #expect(last == .idle, "\(move)")
    }
}

@Test func aGlassArrivingStirsTheSurfaceAndTheLevelNeverOvershoots() throws {
    let moves = try bundledMoves()
    var director = try #require(JugDirector(library: moves, progress: 0.3))
    run(&director, seconds: 1)
    director.setProgress(0.5)
    var levels: [Float] = [], leaned = false
    run(&director, seconds: 3) { now, frame in
        levels.append(now.fill)
        if simd_distance(JugDirector.turn(frame.vessel) * frame.water.normal, moves.water.up) > 0.01 { leaned = true }
    }
    #expect(leaned)
    #expect(levels == levels.sorted())
    #expect(levels.last == 0.5)
    #expect(director.pace == .idle)
}

// MARK: Light

@Test func anIdleJugAsksForTheSlowClockAndAStillOneForNone() throws {
    let moves = try bundledMoves()
    var director = try #require(JugDirector(library: moves, progress: 0.7))
    // Idle for a whole glance loop, blinks included: never the fast clock.
    var lively = 0
    run(&director, seconds: 13) { now, _ in if now.pace != .idle { lively += 1 } }
    #expect(lively == 0, "\(lively) of 780 frames ask for more than the slow clock")
    #expect(director.frameChanged)
    // A move wants the fast clock, and hands back.
    director.play(JugDirector.tapMove)
    #expect(director.pace == .lively)
    run(&director, seconds: 6)
    #expect(director.pace == .idle)

    // Saving power: one pose, no clock at all, and nothing changes from frame to frame.
    director.saving = true
    #expect(director.currentMove == JugDirector.idle)
    var frame = JugDirector.Frame(joints: moves.rest)
    director.advance(by: 1.0 / 60, into: &frame)
    #expect(director.frameChanged)
    #expect(director.pace == .still)
    let held = frame
    for _ in 0..<120 {
        director.advance(by: 1.0 / 60, into: &frame)
        #expect(!director.frameChanged)
    }
    #expect(frame == held)
    // A glass while saving: the level eases shortly, then stillness again. No bounce.
    director.waterChanged(from: 2_800, to: 3_250, goal: 4_000)
    #expect(director.currentMove == JugDirector.idle)
    #expect(director.pace == .lively)
    run(&director, seconds: 0.5)
    #expect(director.pace == .still)
    #expect(director.fill == 3_250.0 / 4_000)
    // Asked to move, it does not.
    director.play(JugDirector.tapMove)
    #expect(director.currentMove == JugDirector.idle)
    // Power is back: the idle loop runs again.
    director.saving = false
    #expect(director.pace == .idle)
}

@MainActor @Test func lowPowerModeOrAHotPhoneAsksTheJugToSave() async throws {
    #expect(!JugPower.Reading().asksToSave)
    #expect(JugPower.Reading(lowPowerMode: true).asksToSave)
    #expect(!JugPower.Reading(thermalState: .fair).asksToSave)
    #expect(JugPower.Reading(thermalState: .serious).asksToSave)
    #expect(JugPower.Reading(thermalState: .critical).asksToSave)

    // The phone's state is handed in, and so is the notification centre that says it changed.
    final class Phone: @unchecked Sendable { var reading = JugPower.Reading() }
    let phone = Phone()
    let centre = NotificationCenter()
    let power = JugPower(centre: centre, forced: false) { phone.reading }
    #expect(!power.isSaving)
    func settle() async {
        for _ in 0..<20 { await Task.yield() }
        try? await Task.sleep(for: .milliseconds(20))
    }
    phone.reading.lowPowerMode = true
    #expect(!power.isSaving)
    centre.post(name: .NSProcessInfoPowerStateDidChange, object: nil)
    await settle()
    #expect(power.isSaving)
    phone.reading.lowPowerMode = false
    centre.post(name: .NSProcessInfoPowerStateDidChange, object: nil)
    await settle()
    #expect(!power.isSaving)
    phone.reading.thermalState = .serious
    centre.post(name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
    await settle()
    #expect(power.isSaving)
    phone.reading.thermalState = .nominal
    power.refresh()
    #expect(!power.isSaving)
    // The Debug launch argument saves whatever the phone says.
    #expect(JugPower(centre: centre, forced: true) { JugPower.Reading() }.isSaving)
    #expect(!JugPower.forcedByLaunch)
}

// MARK: No allocation while the jug runs

/// The C library's hook for tools that watch the heap: called for every allocation and release.
private typealias HeapWatcher = @convention(c) (UInt32, UInt, UInt, UInt, UInt, UInt32) -> Void
private nonisolated(unsafe) var watchedThread: pthread_t?
private nonisolated(unsafe) var allocationsSeen = 0
private nonisolated(unsafe) var smallestCounted: UInt = 0

/// How many times `work` asked the heap for `bytes` or more at once, on this thread. Nil where the C
/// library has no hook to count with.
private func allocations(of bytes: UInt, during work: () -> Void) -> Int? {
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "malloc_logger") else { return nil }
    let hook = symbol.assumingMemoryBound(to: HeapWatcher?.self)
    let before = hook.pointee
    allocationsSeen = 0
    smallestCounted = bytes
    watchedThread = pthread_self()
    hook.pointee = { kind, _, size, resized, _, _ in
        // 2 marks an allocation; with 4 as well it is a resize, whose new size comes third.
        guard kind & 2 != 0, let thread = watchedThread, pthread_equal(pthread_self(), thread) != 0 else { return }
        if (kind & 4 != 0 ? resized : size) >= smallestCounted { allocationsSeen += 1 }
    }
    work()
    hook.pointee = before
    watchedThread = nil
    return allocationsSeen
}

/// The app's own per-frame code copies and makes no table while the jug runs. This is a Debug
/// build, where Swift's unoptimised loops ask the heap for a few bytes at every turn, so what is
/// counted here is anything the size of a table (the smallest, the spill's eight pieces, is 384
/// bytes). That an optimised build asks the heap for nothing at all, not one byte, is measured by
/// design/jug-3d/tools/frame_cost.sh, which compiles these same files the way a release is.
@Test func theDirectorTheLevelAndTheSloshCopyNoTableWhileTheJugRuns() throws {
    let moves = try bundledMoves()
    var director = try #require(JugDirector(library: moves, progress: 0.9))
    var frame = JugDirector.Frame(joints: moves.rest)
    let table: UInt = 256
    #expect(MemoryLayout<JugSpillPiece>.stride * JugSpill.pieces >= Int(table))
    // The count itself has to work here: a known allocation is seen.
    let control = allocations(of: table) { _ = [Int](repeating: 1, count: 4_096).reduce(0, +) }
    guard let control, control > 0 else {
        Issue.record("This system's C library does not report allocations; the check cannot run here.")
        return
    }
    // A busy stretch: idle with blinks, a glass, the goal's cheer with its overflow, a further glass
    // with another, a tap, a look, an undo. Asking for a move may allocate (it is not per frame);
    // letting time pass may not.
    // The first frame takes the pose's table for its own, once; from then on it is written in place.
    director.advance(by: 1.0 / 60, into: &frame)
    var perFrame = 0
    func pass(_ seconds: Float) {
        perFrame += allocations(of: table) {
            var left = Int(seconds * 60)
            while left > 0 {
                director.advance(by: 1.0 / 60, into: &frame)
                left -= 1
            }
        } ?? 0
    }
    pass(8)
    director.waterChanged(from: 3_600, to: 4_050, goal: 4_000)
    pass(4)
    director.waterChanged(from: 4_050, to: 4_500, goal: 4_000)
    pass(3)
    director.play(JugDirector.tapMove)
    director.gaze = SIMD2(0.5, -0.3)
    pass(3)
    director.gaze = nil
    director.mood = "Happy"
    director.waterChanged(from: 4_500, to: 3_000, goal: 4_000)
    pass(4)
    #expect(perFrame == 0, "\(perFrame) tables made in 22 seconds of frames")
}
