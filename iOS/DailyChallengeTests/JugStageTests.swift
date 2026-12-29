import Foundation
import RealityKit
import simd
import Testing
import UIKit
@testable import Daily_Challenge

// The model the app ships, loaded inside the app by the same code as Today (`JugStage.load()`): a
// model file that no longer fits the moves, or a renderer that reads it differently, fails here
// rather than quietly leaving the flat jug on screen. The moves and the director have their own
// tests in JugCharacterTests, which need no RealityKit.

private let emptyDay = JugStage.Day(millilitres: 0, goal: 4_000, reduceMotion: false, visible: true)

@MainActor private func skinned(in root: Entity) -> ModelEntity? {
    var waiting = [root]
    while let entity = waiting.popLast() {
        if let model = entity as? ModelEntity, !model.jointNames.isEmpty { return model }
        waiting.append(contentsOf: entity.children)
    }
    return nil
}

/// The water the app draws, and the pieces of it that run over.
@MainActor private func named(_ name: String, in root: Entity) -> Entity? {
    var waiting = [root]
    while let entity = waiting.popLast() {
        if entity.name == name { return entity }
        waiting.append(contentsOf: entity.children)
    }
    return nil
}

/// The ids of every part of every mesh under `root`.
@MainActor private func parts(in root: Entity) -> [String] {
    var found: [String] = []
    var waiting = [root]
    while let entity = waiting.popLast() {
        waiting.append(contentsOf: entity.children)
        found += entity.components[ModelComponent.self]?.mesh.contents.models.flatMap(\.parts).map(\.id) ?? []
    }
    return found
}

@MainActor @Test func theBundledModelLoadsWithEveryJointAndPartTheAppNeedsAndItsWaterFitsItsGlass() async throws {
    let stage = JugStage()
    let root = await stage.load()
    #expect(root != nil)
    #expect(stage.phase == .ready)
    let fit = try #require(stage.fit)
    #expect(fit.missingJoints == [])
    #expect(fit.joints == 50)
    #expect(fit.missingParts == [])
    // The vessel the moves file describes lies in this model's glass, the right way up.
    #expect(fit.water == [])
    // What the water costs to draw: the wall's two triangles a cell and the surface's fan; and the
    // pieces that can run over.
    #expect(fit.waterTriangles == 36 * 72 * 2 + 72)
    #expect(fit.spillTriangles == 9 * 224)
    // Loading again answers with the same jug.
    #expect(await stage.load() === root)
    // The model's own water (a ball that could not reach the neck) is not drawn any more.
    let all = try #require(root)
    #expect(parts(in: all).contains("Jug_Glass"))
    #expect(!parts(in: all).contains("Jug_Water"))
    #expect(named("JugWater", in: all) != nil)
    // Eight pieces to fall, and the puddle they leave.
    #expect(named("JugSpill", in: all)?.children.count == JugSpill.pieces + 1)
    #expect(named("JugPuddle", in: all)?.isEnabled == false)
}

@MainActor @Test func theStillPoseOnTheModelIsTheDirectorsJointForJointAndItsWaterStandsAtTheBrim() async throws {
    let file = try #require(Bundle.main.url(forResource: "JugClips", withExtension: "bin"))
    let moves = try JugClipLibrary(data: Data(contentsOf: file))
    // Reduce Motion and a full day: one pose, with nothing left to time.
    let stage = JugStage()
    stage.dayChanged(from: emptyDay, to: JugStage.Day(millilitres: 4_000, goal: 4_000, reduceMotion: true, visible: true))
    let root = try #require(await stage.load())
    let model = try #require(skinned(in: root))
    // The still picture stays until the renderer has shown two frames of the model.
    #expect(!stage.hasDrawn)
    stage.presented(1)
    #expect(!stage.hasDrawn)
    stage.presented(2)
    #expect(stage.hasDrawn)
    var director = try #require(JugDirector(library: moves, progress: 1))
    director.reduceMotion = true
    let want = director.advance(by: 0)

    #expect(model.jointNames.count == 50)
    for (index, path) in model.jointNames.enumerated() {
        let name = String(path.split(separator: "/").last ?? "")
        let source = try #require(moves.jointNames.firstIndex(of: name), "\(path)")
        let got = model.jointTransforms[index], joint = want.joints[source]
        #expect(simd_distance(got.translation, joint.translation) < 1e-5, "\(name)")
        #expect(abs(abs(simd_dot(got.rotation.vector, joint.rotation)) - 1) < 1e-4, "\(name)")
        #expect(simd_distance(got.scale, joint.scale) < 1e-5, "\(name)")
    }
    // The water is where the director says the glass is, and full to the brim.
    let water = try #require(named("JugWater", in: root))
    #expect(water.isEnabled)
    #expect(water.parent?.components[ModelComponent.self]?.mesh.contents.models.flatMap(\.parts)
        .contains { $0.id == "Jug_Glass" } == true)
    let placed = water.transform.matrix
    for column in 0..<4 {
        #expect(simd_distance(placed[column], want.vessel[column]) < 1e-5, "column \(column)")
    }
    #expect(stage.fill == 1)
    #expect(abs(want.water.height - moves.water.brim) < 1e-3)
    // In the picture's own space the glass stands all but upright (the idle loop's first pose leans
    // it by under a degree), and its middle is the belly's: 0.11 m above the floor.
    let up = water.convert(direction: SIMD3<Float>(0, 1, 0), to: nil)
    #expect(simd_distance(up, SIMD3<Float>(0, 1, 0)) < 0.02)
    // The surface itself is level to the picture, whatever the glass does.
    let level = water.convert(direction: want.water.normal, to: nil)
    #expect(simd_distance(level, SIMD3<Float>(0, 1, 0)) < 1e-4)
    let middle = water.convert(position: SIMD3<Float>.zero, to: nil)
    #expect(simd_distance(middle, SIMD3<Float>(0, 0.110, 0)) < 2e-3)
    // Standing still, nothing more is drawn once the pose has been.
    var beats: [JugStage.Beat] = []
    for _ in 0..<12 { beats.append(stage.tick(1.0 / 60)) }
    #expect(beats.filter(\.draws).count <= 3)
    #expect(beats.last == JugStage.Beat(draws: false, rests: true))
}

@MainActor @Test func aTapMovesTheSkeletonAnEmptyDayDrawsNoWaterAndAHiddenJugDoesNothingAtAll() async throws {
    let stage = JugStage()
    let root = try #require(await stage.load())
    let model = try #require(skinned(in: root))
    let water = try #require(named("JugWater", in: root))
    // Nothing drunk yet: no water is drawn.
    #expect(!water.isEnabled)

    let standing = model.jointTransforms
    stage.tapped()
    for _ in 0..<45 { #expect(stage.tick(1.0 / 60) == JugStage.Beat(draws: true, rests: false, rate: JugStage.livelyRate)) }
    #expect(model.jointTransforms != standing)

    let glass = JugStage.Day(millilitres: 450, goal: 4_000, reduceMotion: false, visible: true)
    stage.dayChanged(from: emptyDay, to: glass)
    for _ in 0..<120 { stage.tick(1.0 / 60) }
    #expect(water.isEnabled)
    #expect(stage.fill == 450.0 / 4_000)

    // Hidden (the app is not active, another tab shows, the jug is scrolled away): no pose is worked
    // out, nothing is put on the model, nothing is to be drawn, and the clock is told to stop.
    var hidden = glass
    hidden.visible = false
    stage.dayChanged(from: glass, to: hidden)
    #expect(!stage.isVisible)
    let held = model.jointTransforms
    let advances = stage.advances, poses = stage.poses
    for _ in 0..<30 { #expect(stage.tick(1.0 / 60) == JugStage.Beat(draws: false, rests: true)) }
    #expect(model.jointTransforms == held)
    #expect(stage.advances == advances && stage.poses == poses)
    // Water added meanwhile waits, with its bounce, for the jug to be seen again.
    var more = hidden
    more.millilitres = 900
    stage.dayChanged(from: hidden, to: more)
    for _ in 0..<30 { stage.tick(1.0 / 60) }
    #expect(stage.advances == advances && stage.poses == poses)
    #expect(stage.fill == 450.0 / 4_000)
    var back = more
    back.visible = true
    stage.dayChanged(from: more, to: back)
    #expect(stage.currentMove == JugDirector.glassMove)
    for _ in 0..<30 { stage.tick(1.0 / 60) }
    #expect(model.jointTransforms != held)
    #expect(stage.advances == advances + 30)
    for _ in 0..<240 { stage.tick(1.0 / 60) }
    #expect(stage.fill == 900.0 / 4_000)
    // Idle again: the slow clock, every frame of it drawn.
    #expect(stage.tick(1.0 / 30) == JugStage.Beat(draws: true, rests: false, rate: JugStage.idleRate))
    #expect(JugStage.idleRate == 30 && JugStage.livelyRate == 60)
}

@MainActor @Test func savingPowerTheJugStandsStillIsDrawnOnlyWhenItChangesAndSpillsNothing() async throws {
    let low = JugStage.Day(millilitres: 3_600, goal: 4_000, reduceMotion: false, visible: true, saving: true)
    let stage = JugStage()
    stage.dayChanged(from: emptyDay, to: low)
    let root = try #require(await stage.load())
    let model = try #require(skinned(in: root))
    stage.presented(2)
    // The real level at once: no glide from the still picture's.
    #expect(stage.fill == 0.9)
    var beats: [JugStage.Beat] = []
    for _ in 0..<10 { beats.append(stage.tick(1.0 / 60)) }
    #expect(beats.filter(\.draws).count <= 3)
    #expect(beats.last == JugStage.Beat(draws: false, rests: true))
    let pose = model.jointTransforms, poses = stage.poses
    for _ in 0..<120 { #expect(!stage.tick(1.0 / 60).draws) }
    #expect(model.jointTransforms == pose && stage.poses == poses)
    // A tap and a cue move nothing.
    stage.tapped()
    stage.play(JugCue(.dance))
    #expect(stage.currentMove == JugDirector.idle)
    // The glass over the goal: no cheer, no water in the air; the level eases up over a few frames
    // and the jug rests again.
    var over = low
    over.millilitres = 4_050
    stage.dayChanged(from: low, to: over)
    #expect(stage.currentMove == JugDirector.idle)
    #expect(!stage.isSpilling)
    var drawn = 0
    for _ in 0..<60 { if stage.tick(1.0 / 60).draws { drawn += 1 } }
    #expect(drawn > 3 && drawn < 45)
    #expect(stage.fill == 1)
    #expect(stage.tick(1.0 / 60) == JugStage.Beat(draws: false, rests: true))
    #expect(named("JugSpill", in: root)?.children.allSatisfy { !$0.isEnabled || $0.name == "JugPuddle" } == true)
    // Over its goal all the same: the puddle is there, at once.
    #expect(named("JugPuddle", in: root)?.isEnabled == true)
    // The body has not moved; only the drop at the lip hangs heavier over a jug that has run over.
    let rested = pose[try #require(model.jointNames.firstIndex { $0.hasSuffix("/body") })]
    #expect(try joint("body", of: model) == rested)
    #expect(try joint("drop", of: model).scale.x > 1.2)
    // Power is back: the jug idles again.
    var lively = over
    lively.saving = false
    stage.dayChanged(from: over, to: lively)
    #expect(stage.tick(1.0 / 30) == JugStage.Beat(draws: true, rests: false, rate: JugStage.idleRate))
    for _ in 0..<30 { stage.tick(1.0 / 30) }
    #expect(model.jointTransforms != pose)
}

@MainActor @Test func waterPastTheGoalRunsOverOnlyForAJugThatReactsToWater() async throws {
    let near = JugStage.Day(millilitres: 3_800, goal: 4_000, reduceMotion: false, visible: true)
    let stage = JugStage()
    stage.dayChanged(from: emptyDay, to: near)
    let root = try #require(await stage.load())
    let pieces = try #require(named("JugSpill", in: root)).children.filter { $0.name != "JugPuddle" }
    #expect(pieces.count == JugSpill.pieces)
    stage.presented(2)
    var over = near
    over.millilitres = 4_250
    stage.dayChanged(from: near, to: over)
    #expect(stage.currentMove == JugDirector.goalMove)
    #expect(stage.isSpilling)
    var flying = 0
    for _ in 0..<240 {
        stage.tick(1.0 / 60)
        flying = max(flying, pieces.count(where: \.isEnabled))
    }
    #expect(flying > 0 && flying <= JugSpill.pieces)
    #expect(pieces.allSatisfy { !$0.isEnabled })
    #expect(!stage.isSpilling)
    #expect(stage.fill == 1)
    // What stays: the puddle beside the jug.
    #expect(named("JugPuddle", in: root)?.isEnabled == true)

    // Told not to react, the same water only fills the jug.
    var quiet = near
    quiet.reactsToWater = false
    let other = JugStage()
    other.dayChanged(from: emptyDay, to: quiet)
    let otherRoot = try #require(await other.load())
    other.presented(2)
    var quietOver = quiet
    quietOver.millilitres = 4_250
    other.dayChanged(from: quiet, to: quietOver)
    #expect(other.currentMove == JugDirector.idle)
    #expect(!other.isSpilling)
    for _ in 0..<240 { other.tick(1.0 / 60) }
    #expect(other.fill == 1)
    #expect(named("JugSpill", in: otherRoot)?.children.allSatisfy { !$0.isEnabled || $0.name == "JugPuddle" } == true)
}

/// The water mesh's points as they stand in the vessel's space, turned as its body is: the wall's
/// first, then the surface's edge and its middle.
@MainActor private func waterPoints(_ water: JugWaterMesh) throws -> [SIMD3<Float>] {
    let body = try #require(water.entity.children.first { $0.name == "JugWaterBody" })
    let mesh = try #require(body.components[ModelComponent.self]?.mesh.lowLevelMesh)
    var points: [SIMD3<Float>] = []
    mesh.withUnsafeBytes(bufferIndex: 0) { raw in
        let numbers = raw.bindMemory(to: Float.self)
        for vertex in 0..<(numbers.count / 6) {
            points.append(body.orientation.act(SIMD3(numbers[vertex * 6], numbers[vertex * 6 + 1], numbers[vertex * 6 + 2])))
        }
    }
    return points
}

@MainActor @Test func waterInTheBellyIsTurnedInsteadOfWrittenAndStandsWhereItWasAsked() throws {
    let movesFile = try #require(Bundle.main.url(forResource: "JugClips", withExtension: "bin"))
    let vessel = try JugClipLibrary(data: Data(contentsOf: movesFile)).water
    let water = try JugWaterMesh(vessel: vessel)
    let wall = vessel.rows * vessel.columns
    let radius = simd_length(vessel.point(row: 1, column: 0))
    let height = vessel.height(share: 0.6)
    #expect(water.show(JugWaterSurface(normal: SIMD3(0, 1, 0), height: height, isEmpty: false)))
    #expect(water.writes == 1)
    // The idle loop's sway and more: leaning up to five degrees, every way round.
    for step in 1...24 {
        let lean = Float(step) / 24 * 5 * .pi / 180, round = Float(step) * 1.1
        let normal = SIMD3<Float>(sin(lean) * cos(round), cos(lean), sin(lean) * sin(round))
        #expect(water.show(JugWaterSurface(normal: normal, height: height, isEmpty: false)))
        #expect(water.writes == 1, "written again at step \(step)")
        let points = try waterPoints(water)
        #expect(points.count == wall + vessel.columns + 1)
        // The surface lies where it was asked, level with the ground.
        #expect(points[wall...].allSatisfy { abs(simd_dot(normal, $0) - height) < 2e-5 }, "step \(step)")
        // The body under it is still the belly's ball (a point on the water's edge lies on a chord
        // of the grid, a twentieth of a millimetre inside), and none of it stands above the surface.
        #expect(points[..<wall].allSatisfy { simd_length($0) <= radius + 1e-5 && simd_length($0) > radius - 0.0001 })
        #expect(points[..<wall].allSatisfy { simd_dot(normal, $0) - height < 2e-5 }, "step \(step)")
    }
    // A level that moved is written.
    #expect(water.show(JugWaterSurface(normal: SIMD3(0, 1, 0), height: vessel.height(share: 0.65), isEmpty: false)))
    #expect(water.writes == 2)

    // Water that reaches the neck cannot be turned: the neck is no ball. A lean too slight to see
    // (0.04 mm at the lip) leaves it as it is; one that can be seen is written, and stands as asked.
    let high = vessel.height(share: 0.97)
    #expect(water.show(JugWaterSurface(normal: SIMD3(0, 1, 0), height: high, isEmpty: false)))
    #expect(water.writes == 3)
    let slight = simd_normalize(SIMD3<Float>(0.0005, 1, 0))
    #expect(!water.show(JugWaterSurface(normal: slight, height: high, isEmpty: false)))
    #expect(water.writes == 3)
    let plain = simd_normalize(SIMD3<Float>(0.01, 1, 0.004))
    #expect(water.show(JugWaterSurface(normal: plain, height: high, isEmpty: false)))
    #expect(water.writes == 4)
    #expect(try waterPoints(water)[wall...].allSatisfy { abs(simd_dot(plain, $0) - high) < 2e-5 })
    // Slight leans do not add up: each is measured from what was last written.
    var drifting = plain
    for _ in 0..<40 {
        drifting = simd_normalize(drifting + SIMD3<Float>(0.0004, 0, 0))
        water.show(JugWaterSurface(normal: drifting, height: high, isEmpty: false))
    }
    #expect(water.writes > 4)
    let last = try waterPoints(water)
    #expect(last[wall...].allSatisfy { abs(simd_dot(drifting, $0) - high) <= JugWaterMesh.unseen * 1.5 })

    // A surface wanted exactly is written however little it moved (the still pictures).
    let before = water.writes
    #expect(water.show(JugWaterSurface(normal: simd_normalize(drifting + SIMD3<Float>(0.0001, 0, 0)), height: high, isEmpty: false),
                       exactly: true))
    #expect(water.writes == before + 1)
    // No water: nothing is drawn, and water that comes back is written afresh.
    #expect(water.show(JugWaterSurface()))
    #expect(!water.entity.isEnabled)
    #expect(water.show(JugWaterSurface(normal: SIMD3(0, 1, 0), height: height, isEmpty: false)))
    #expect(water.entity.isEnabled)
    #expect(water.writes == before + 2)
    // What is left unwritten is under a tenth of a point at Today's size, and well inside the room
    // the full jug's water keeps from the rim.
    #expect(JugWaterMesh.unseen * Float(JugStage.pointsPerMetre(height: 194)) < 0.1)
    #expect(JugWaterMesh.unseen < vessel.clearance / 3)
}

@MainActor @Test func aJugThatOnlyBreathesAndSwaysDoesNotWriteItsWaterAtEveryFrame() async throws {
    // Up to about seven eighths of the goal the water lies in the belly: the idle loop is drawn at
    // every beat of the slow clock and writes no vertex at all.
    let half = JugStage.Day(millilitres: 2_250, goal: 4_000, reduceMotion: false, visible: true)
    let stage = JugStage()
    stage.dayChanged(from: emptyDay, to: half)
    _ = try #require(await stage.load())
    stage.presented(2)
    for _ in 0..<180 { stage.tick(1.0 / 60) }
    #expect(stage.currentMove == JugDirector.idle)
    var before = (poses: stage.poses, writes: stage.waterWrites)
    for _ in 0..<300 { #expect(stage.tick(1.0 / 30).draws) }
    #expect(stage.poses - before.poses == 300)
    #expect(stage.waterWrites == before.writes)
    // A glass arriving moves the water for all to see: it is written with nearly every frame.
    stage.dayChanged(from: half, to: JugStage.Day(millilitres: 2_700, goal: 4_000, reduceMotion: false, visible: true))
    before.writes = stage.waterWrites
    for _ in 0..<20 { stage.tick(1.0 / 60) }
    #expect(stage.waterWrites - before.writes >= 18)

    // A full jug's water stands in the neck, which is no ball, and at the rim, whose lowest point
    // moves as the jug sways: it is written whenever it has visibly moved, which in the idle loop
    // is most frames (about three in four) and never more than once a frame.
    let full = JugStage()
    full.dayChanged(from: emptyDay, to: JugStage.Day(millilitres: 4_000, goal: 4_000, reduceMotion: false, visible: true))
    _ = try #require(await full.load())
    full.presented(2)
    for _ in 0..<180 { full.tick(1.0 / 60) }
    before = (poses: full.poses, writes: full.waterWrites)
    for _ in 0..<300 { full.tick(1.0 / 30) }
    let written = full.waterWrites - before.writes
    #expect(written > 0, "the full jug's water still follows the sway")
    #expect(written < 300, "the full jug's water was written \(written) times in 300 idle frames")
}

@MainActor @Test func theLiveJugTakesOverAtTheStillPicturesLevelAndThenFindsItsOwn() async throws {
    // 3,150 of 4,000: the still picture shows six eighths, the truth is 0.7875.
    let day = JugStage.Day(millilitres: 3_150, goal: 4_000, reduceMotion: false, visible: true)
    #expect(JugCharacterView.Still.eighths(millilitres: 3_150, goal: 4_000) == 6)
    let stage = JugStage()
    stage.dayChanged(from: emptyDay, to: day)
    _ = try #require(await stage.load())
    #expect(stage.fill == 0.75)
    // While the still is on top the level waits.
    for _ in 0..<20 { stage.tick(1.0 / 60) }
    #expect(stage.fill == 0.75)
    #expect(!stage.tick(1.0 / 60).rests)
    stage.presented(2)
    #expect(stage.hasDrawn)
    var levels: [Float] = []
    for _ in 0..<180 {
        stage.tick(1.0 / 60)
        levels.append(try #require(stage.fill))
    }
    #expect(levels == levels.sorted())
    #expect(levels.last == 3_150.0 / 4_000)
    #expect(stage.currentMove == JugDirector.idle)
    // With Reduce Motion the real level is there from the first frame.
    var reduced = day
    reduced.reduceMotion = true
    let still = JugStage()
    still.dayChanged(from: emptyDay, to: reduced)
    _ = try #require(await still.load())
    #expect(still.fill == 3_150.0 / 4_000)
    // Every eighth the pictures show is a level the live jug can stand at.
    for eighths in 0...8 {
        #expect(JugCharacterView.Still.eighths(millilitres: eighths * 500, goal: 4_000) == eighths)
    }
}

@MainActor private func joint(_ name: String, of model: ModelEntity) throws -> Transform {
    let index = try #require(model.jointNames.firstIndex { $0.split(separator: "/").last.map(String.init) == name })
    return model.jointTransforms[index]
}

@MainActor @Test func aMoveAFaceAndALookAskedForFromOutsideReachTheModel() async throws {
    let file = try #require(Bundle.main.url(forResource: "JugClips", withExtension: "bin"))
    let moves = try JugClipLibrary(data: Data(contentsOf: file))
    let floor = try #require(moves.jointNames.firstIndex(of: "cog").map { moves.rest[$0].translation.y })
    // Asked for before the model is there, as a screen does when it appears: the jump waits for it.
    let stage = JugStage()
    stage.play(JugCue(.jump))
    stage.wear(.sleepy)
    let root = try #require(await stage.load())
    let model = try #require(skinned(in: root))
    #expect(stage.currentMove == "Jump")
    #expect(stage.lift == 0)
    var highest: Float = 0
    var lifted: CGFloat = 0
    for _ in 0..<60 {
        stage.tick(1.0 / 60)
        highest = max(highest, try joint("cog", of: model).translation.y)
        lifted = max(lifted, stage.lift)
    }
    #expect(highest - floor > 0.04)
    // The floor shadow is told how high the jug is, and that it has landed.
    #expect(lifted > 0.8)
    for _ in 0..<120 { stage.tick(1.0 / 60) }
    #expect(stage.currentMove == JugDirector.idle)
    #expect(stage.lift == 0)

    // The sleepy face asked for at the start is worn now that no move brings its own.
    var plain = try #require(JugDirector(library: moves, progress: 0))
    plain.reduceMotion = true
    let open = plain.advance(by: 0)
    let lid = try #require(moves.jointNames.firstIndex(of: "lid_up_2_L"))
    #expect(simd_distance(try joint("lid_up_2_L", of: model).rotation.vector, open.joints[lid].rotation) > 0.01)

    stage.look(SIMD2(1, 0))
    for _ in 0..<30 { stage.tick(1.0 / 60) }
    let aim = try joint("pupil_aim_L", of: model).rotation.vector
    #expect(abs(abs(simd_dot(aim, JugDirector.look(SIMD2(1, 0)))) - 1) < 1e-4)
}

@MainActor @Test func aJugToldNotToReactToWaterOnlyRaisesItsLevel() async throws {
    let quiet = JugStage.Day(millilitres: 0, goal: 4_000, reduceMotion: false, visible: true, reactsToWater: false)
    let stage = JugStage()
    stage.dayChanged(from: emptyDay, to: quiet)
    let root = try #require(await stage.load())
    var full = quiet
    full.millilitres = 4_000
    stage.dayChanged(from: quiet, to: full)
    #expect(stage.currentMove == JugDirector.idle)
    for _ in 0..<180 { stage.tick(1.0 / 60) }
    #expect(named("JugWater", in: root)?.isEnabled == true)
    #expect(stage.fill == 1)
    // Left to itself the same glass is worth a cheer.
    var lively = full
    lively.reactsToWater = true
    lively.millilitres = 3_000
    stage.dayChanged(from: full, to: lively)
    var again = lively
    again.millilitres = 4_000
    stage.dayChanged(from: lively, to: again)
    #expect(stage.currentMove == JugDirector.goalMove)
}

@MainActor @Test func everyStandInPictureIsInTheAppInTheShapeTheLayoutGivesIt() throws {
    let shape = JugCharacterView.Still.size.width / JugCharacterView.Still.size.height
    for level in 0...8 {
        let image = try #require(UIImage(named: "JugFill\(level)"), "JugFill\(level)")
        #expect(abs(image.size.width / image.size.height - shape) < 0.001, "JugFill\(level)")
    }
    for millilitres in stride(from: 0, through: 4_500, by: 50) {
        #expect(UIImage(named: JugCharacterView.Still.name(millilitres: millilitres, goal: 4_000)) != nil)
    }
}

// MARK: The legs

@MainActor @Test func theLegsEndInTheWallOfTheGlassSoNothingOfThemStandsInAnEmptyBowl() async throws {
    let movesFile = try #require(Bundle.main.url(forResource: "JugClips", withExtension: "bin"))
    let vessel = try JugClipLibrary(data: Data(contentsOf: movesFile)).water
    let modelFile = try #require(Bundle.main.url(forResource: "Jug", withExtension: "usdz"))
    let jug = try await Entity(contentsOf: modelFile)
    // The bowl is a ball about the place where the joint "body" was built; its radius is how far
    // below that place the inside of the glass's bottom lies.
    let bowl = -vessel.floor
    #expect(abs(bowl - 0.0554) < 1e-5)
    var legs: [String: Float] = [:]
    var waiting = [jug]
    while let entity = waiting.popLast() {
        waiting.append(contentsOf: entity.children)
        guard let mesh = entity.components[ModelComponent.self]?.mesh else { continue }
        let built = mesh.contents.skeletons.lazy.flatMap(\.joints)
            .first { $0.name.split(separator: "/").last == "body" }?.inverseBindPoseMatrix.inverse
        for part in mesh.contents.models.flatMap(\.parts) where part.id.hasPrefix("Leg_") {
            let middle = try #require(built, "\(part.id) has no joint body").columns.3
            let nearest = part.positions.elements.map { simd_distance($0, SIMD3(middle.x, middle.y, middle.z)) }.min()
            legs[part.id] = try #require(nearest)
        }
    }
    #expect(legs.keys.sorted() == ["Leg_L", "Leg_R"])
    // In the model as it came from Blender each hose ended in a ball that reached 6 mm into the
    // bowl. Now it ends in the wall of the glass, 0.3 mm outside the bowl (design/jug-3d,
    // tools/seat_app_legs.py): not in the bowl, and no further out either, so that a jug with
    // water in it shows as much of its legs in the wall as it always did.
    for (leg, nearest) in legs {
        #expect(nearest > bowl + 0.0002, "\(leg) comes within \(nearest * 1000) mm of the belly's middle; the bowl is \(bowl * 1000) mm")
        #expect(nearest < bowl + 0.0005, "\(leg) ends \((nearest - bowl) * 1000) mm outside the bowl: less of it shows in the glass's wall than before")
    }
}

// MARK: When the phone cannot draw the jug

/// A canvas for `stage` in a window of the tests' own app, as a screen shows it: in a window, in an
/// active scene, with nothing over it.
@MainActor private func shown(_ stage: JugStage, scale: CGFloat = 1) throws -> (window: UIWindow, canvas: JugCanvasView) {
    let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        .first { $0.activationState == .foregroundActive }, "the tests' app has no active scene")
    let window = UIWindow(windowScene: scene)
    window.frame = CGRect(x: 0, y: 0, width: 400, height: 440)
    let canvas = JugCanvasView(stage: stage)
    canvas.frame = CGRect(x: 0, y: 0, width: JugStage.viewSize.width * scale, height: JugStage.viewSize.height * scale)
    window.addSubview(canvas)
    window.isHidden = false
    canvas.layoutIfNeeded()
    return (window, canvas)
}

/// Lets the app run, the canvas's clock with it, until `done` or for `seconds` at most.
@MainActor private func wait(upTo seconds: Double = 5, until done: () -> Bool) async {
    let end = ContinuousClock.now + .seconds(seconds)
    while !done(), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(10)) }
}

private let someDay = JugStage.Day(millilitres: 3_150, goal: 4_000, reduceMotion: false, visible: true)

/// What every jug that cannot be drawn comes to: the still picture's turn, for good, and nothing kept.
@MainActor private func expectTheStillPictureForGood(_ stage: JugStage, _ canvas: JugCanvasView) async {
    // `JugCharacterView` shows the still picture while `hasDrawn` is false and takes the canvas
    // away once the phase is `failed`.
    #expect(stage.phase == .failed)
    #expect(!stage.hasDrawn)
    #expect(!canvas.isRunning)
    // The model is let go, and the shadow is a standing jug's.
    #expect(stage.root == nil && stage.camera == nil)
    #expect(stage.currentMove == nil && stage.fill == nil)
    #expect(stage.lift == 0)
    // Left alone: whatever the screen tells the jug from now on, the phone is asked for nothing.
    let asks = canvas.asks
    stage.tapped()
    stage.play(JugCue(.jump))
    var more = someDay
    more.millilitres = 3_600
    stage.dayChanged(from: someDay, to: more)
    more.dark = true
    stage.dayChanged(from: someDay, to: more)
    stage.redraw()
    canvas.frame.size.width += 20
    canvas.layoutIfNeeded()
    canvas.wake()
    try? await Task.sleep(for: .milliseconds(250))
    #expect(canvas.asks == asks)
    #expect(!canvas.isRunning)
    #expect(stage.phase == .failed && !stage.hasDrawn)
    #expect(stage.tick(1.0 / 60) == JugStage.Beat(draws: false, rests: true))
    #expect(await stage.load() == nil)
    // The picture that stands in is the day's own: 3,600 of 4,000 is seven eighths.
    #expect(JugCharacterView.Still.name(millilitres: more.millilitres, goal: more.goal) == "JugFill7")
}

@MainActor @Test(arguments: [JugFault.layer, .renderer, .drawable])
func aJugThePhoneCannotDrawGivesWayToTheStillPictureOnceAndAsksForNothingMore(_ fault: JugFault) async throws {
    let stage = JugStage()
    stage.injected = fault
    stage.dayChanged(from: emptyDay, to: someDay)
    _ = try #require(await stage.load())
    #expect(stage.phase == .ready)
    let (window, canvas) = try shown(stage)
    defer { window.isHidden = true }
    await wait { stage.phase == .failed }
    // No Metal device or no renderer: asked once. No picture to draw into: the renderer, then the
    // layer twice, a frame apart, and no third time.
    #expect(canvas.asks == (fault == .drawable ? 3 : 1))
    await expectTheStillPictureForGood(stage, canvas)
}

@MainActor @Test func aFrameThatCannotBeDrawnBringsTheStillPictureBackOverAJugThatWasShowing() async throws {
    let stage = JugStage()
    stage.dayChanged(from: emptyDay, to: someDay)
    _ = try #require(await stage.load())
    let (window, canvas) = try shown(stage)
    defer { window.isHidden = true }
    // The real thing first: the renderer draws into the layer and two frames are shown, so the
    // still picture goes and the idle loop runs.
    await wait(upTo: 20) { stage.hasDrawn }
    #expect(stage.hasDrawn)
    #expect(canvas.isRunning)
    #expect(stage.currentMove == JugDirector.idle)
    let drawn = canvas.asks
    #expect(drawn >= 3)
    // In the middle of a jump the next frame throws.
    stage.play(JugCue(.jump))
    await wait { stage.lift > 0.3 }
    #expect(stage.lift > 0.3)
    stage.injected = .frame
    await wait { stage.phase == .failed }
    #expect(canvas.asks > drawn)
    await expectTheStillPictureForGood(stage, canvas)
}

@MainActor @Test func aModelWhoseWaterCannotBeMadeLeavesTheStillPictureAndKeepsNothingOfTheModel() async throws {
    let stage = JugStage()
    stage.injected = .water
    stage.dayChanged(from: emptyDay, to: someDay)
    #expect(await stage.load() == nil)
    // The model itself was whole: every joint and part was found before the water failed.
    let fit = try #require(stage.fit)
    #expect(fit.joints == 50 && fit.missingJoints == [] && fit.missingParts == [])
    #expect(fit.water.count == 1 && fit.water[0].hasPrefix("the water's mesh could not be made"))
    // A canvas for it has nothing to do, and never asks the phone for anything.
    let (window, canvas) = try shown(stage)
    defer { window.isHidden = true }
    try await Task.sleep(for: .milliseconds(150))
    #expect(canvas.asks == 0)
    await expectTheStillPictureForGood(stage, canvas)
}

@MainActor @Test func aLoadWhoseScreenWentAwayIsNotAFailureAndTheJugLoadsWhenItIsBack() async throws {
    // Another tab is chosen while the model is being read: SwiftUI cancels the task that loads it.
    let stage = JugStage()
    let first = Task { await stage.load() }
    first.cancel()
    _ = await first.value
    #expect(stage.phase != .failed)
    // Back on the jug's screen it is loaded, once: one skeleton's joints, one water.
    let root = try #require(await stage.load())
    #expect(stage.phase == .ready)
    let fit = try #require(stage.fit)
    #expect(fit.joints == 50 && fit.missingJoints == [] && fit.missingParts == [] && fit.water == [])
    var waters = 0
    var waiting = [root]
    while let entity = waiting.popLast() {
        waiting.append(contentsOf: entity.children)
        if entity.name == "JugWater" { waters += 1 }
    }
    #expect(waters == 1)
    // Cancelled after the model has arrived, the load is finished all the same.
    let other = JugStage()
    let second = Task { @MainActor in
        let loading = Task { await other.load() }
        for _ in 0..<200 where other.fit == nil { try? await Task.sleep(for: .milliseconds(5)) }
        loading.cancel()
        return await loading.value
    }
    _ = await second.value
    #expect(other.phase == .ready)
}

@MainActor @Test func theCanvasDrawsAtTheScreensOwnScaleInTheLayersColoursAndFollowsItsSize() async throws {
    // Standing still (Reduce Motion), so that every frame asked for here has a reason.
    var day = someDay
    day.reduceMotion = true
    let stage = JugStage()
    stage.dayChanged(from: emptyDay, to: day)
    _ = try #require(await stage.load())
    let (window, canvas) = try shown(stage)
    defer { window.isHidden = true }
    let layer = try #require(canvas.layer as? CAMetalLayer)
    let scale = window.screen.scale
    #expect(scale >= 2)
    #expect(canvas.contentScaleFactor == scale)
    #expect(layer.drawableSize == CGSize(width: (176 * scale).rounded(), height: (196 * scale).rounded()))
    // What the page shows through: bytes coded as sRGB, read as Display P3, colour already
    // multiplied by its own cover, three pictures at most.
    #expect(layer.pixelFormat == .bgra8Unorm_srgb)
    #expect(layer.colorspace?.name == CGColorSpace.displayP3)
    #expect(!layer.isOpaque && !canvas.isOpaque)
    #expect(layer.maximumDrawableCount == 3)
    #expect(layer.device != nil)
    await wait(upTo: 20) { stage.hasDrawn && !canvas.isRunning }
    #expect(stage.hasDrawn)
    // Nothing moves: the clock stands, and nothing more is asked of the phone.
    #expect(!canvas.isRunning)
    let asks = canvas.asks
    try await Task.sleep(for: .milliseconds(200))
    #expect(canvas.asks == asks)
    // The welcome screens' size (300 points of height against 140): the layer follows, the picture
    // is drawn again at that size, a few frames and no more, and the clock stands again.
    let larger = 300.0 / 140
    canvas.frame.size = CGSize(width: 176 * larger, height: 196 * larger)
    canvas.layoutIfNeeded()
    #expect(layer.drawableSize == CGSize(width: (176 * larger * scale).rounded(), height: (196 * larger * scale).rounded()))
    await wait { canvas.asks > asks && !canvas.isRunning }
    #expect(canvas.asks > asks && canvas.asks <= asks + 4)
    #expect(!canvas.isRunning)
    #expect(stage.phase == .ready)
    // Out of its window (another screen pushed over it, its tab left), nothing runs.
    canvas.removeFromSuperview()
    #expect(!canvas.isRunning)
}

// MARK: A screen that scrolls
//
// While the jug's screen is being scrolled, a jug that only idles is not drawn at all, and goes on
// from the same pose when the scroll has stopped. A pour, a move or a look carries on. Waiting for a
// scroll is not a failure and a failure is not a wait: both are counted below.

private func seconds(_ time: Duration) -> Double {
    Double(time.components.seconds) + Double(time.components.attoseconds) / 1e18
}

/// The stage alone, moved on by hand until `done`; says how many moments that took.
@MainActor @discardableResult private func tick(_ stage: JugStage, upTo most: Int = 1_200, until done: () -> Bool) -> Int {
    var ticks = 0
    while !done(), ticks < most {
        stage.tick(1.0 / 60)
        ticks += 1
    }
    return ticks
}

@MainActor @Test func aJugWaitsForAScrollOnlyWhileItOnlyIdles() async throws {
    let scroll = JugScroll()
    let stage = JugStage()
    stage.dayChanged(from: emptyDay, to: someDay)
    _ = try #require(await stage.load())
    // No screen that scrolls: nothing to wait for.
    stage.presented(0)
    #expect(!stage.waitsForScroll && !stage.isScrolled)
    stage.stands(on: scroll)
    scroll.set(moving: true)
    #expect(stage.isScrolled)
    // The still picture is on top until the live jug has been shown: that is not put off.
    #expect(!stage.waitsForScroll)
    for _ in 0..<5 { stage.tick(1.0 / 60) }
    #expect(!stage.waitsForScroll)
    stage.presented(2)
    // The water finds its real level: moving water is not idling.
    #expect(stage.hasDrawn && stage.rate == JugStage.livelyRate && !stage.waitsForScroll)
    tick(stage) { stage.rate == JugStage.idleRate }
    #expect(stage.fill == 3_150.0 / 4_000 && stage.currentMove == JugDirector.idle)
    // The last frames of that are owed (two more after the one that ended it); then only the idle
    // loop is left, and it waits.
    #expect(!stage.waitsForScroll)
    #expect(tick(stage, upTo: 10) { stage.waitsForScroll } == 2)
    #expect(stage.waitsForScroll)
    scroll.set(moving: false)
    #expect(!stage.waitsForScroll)
    scroll.set(moving: true)
    #expect(stage.waitsForScroll)

    // A tap is answered with a wave, a glass with a bounce and moving water, from the first moment
    // to the last and two frames more.
    stage.tapped()
    #expect(stage.currentMove == JugDirector.tapMove && !stage.waitsForScroll)
    #expect(tick(stage) { stage.waitsForScroll } > 30)
    #expect(stage.currentMove == JugDirector.idle)
    var more = someDay
    more.millilitres = 3_650
    stage.dayChanged(from: someDay, to: more)
    #expect(stage.currentMove == JugDirector.glassMove && !stage.waitsForScroll)
    var waited = 0
    let pour = tick(stage) {
        if stage.waitsForScroll { waited += 1 }
        return stage.waitsForScroll
    }
    #expect(pour > 30 && waited == 1)
    #expect(stage.fill == 3_650.0 / 4_000 && stage.currentMove == JugDirector.idle)

    // Eyes told where to look follow the point for as long as it is given.
    stage.look(SIMD2(0.5, -0.2))
    #expect(!stage.waitsForScroll)
    for _ in 0..<120 { stage.tick(1.0 / 60) }
    #expect(!stage.waitsForScroll)
    stage.look(nil)
    tick(stage) { stage.waitsForScroll }
    #expect(stage.waitsForScroll)
    // Another face is put on.
    stage.wear(.happy)
    #expect(!stage.waitsForScroll)
    tick(stage) { stage.waitsForScroll }
    #expect(stage.waitsForScroll)

    // A new size and a new tint are drawn at once: three frames each, as without a scroll.
    stage.redraw()
    for _ in 0..<3 {
        #expect(!stage.waitsForScroll)
        #expect(stage.tick(1.0 / 60).draws)
    }
    #expect(stage.waitsForScroll)
    var dark = more
    dark.dark = true
    stage.dayChanged(from: more, to: dark)
    for _ in 0..<3 {
        #expect(!stage.waitsForScroll)
        #expect(stage.tick(1.0 / 60).draws)
    }
    #expect(stage.waitsForScroll)

    // A blink that has begun ends first, so the jug never waits with its eyes shut. (The canvas
    // stops the clock while the jug waits; here it is moved on to come to a blink. Happy eyes are
    // shut and do not blink, so the open face goes back on first.)
    stage.wear(.open)
    tick(stage) { stage.waitsForScroll }
    #expect(stage.waitsForScroll)
    let quiet = tick(stage, upTo: 3_600) { !stage.waitsForScroll }
    #expect(quiet < 3_600, "the idle loop never blinked")
    #expect(stage.currentMove == JugDirector.idle && stage.rate == JugStage.idleRate)
    let blink = tick(stage, upTo: 120) { stage.waitsForScroll }
    #expect(blink >= 2 && blink <= 30, "a blink lasts a fraction of a second, it took \(blink) sixtieths")
    print("JUG-BLINK first after \(quiet) sixtieths of idling, lasting \(blink) sixtieths")

    // A jug that stands still (Reduce Motion, Low Power) is not drawn anyway: nothing waits.
    var still = dark
    still.saving = true
    stage.dayChanged(from: dark, to: still)
    tick(stage) { stage.tick(0).rests }
    #expect(!stage.waitsForScroll && stage.tick(1.0 / 60) == JugStage.Beat(draws: false, rests: true))
    // Gone from its screen, the jug no longer hears of the scroll.
    stage.dayChanged(from: still, to: dark)
    tick(stage) { stage.waitsForScroll }
    #expect(stage.waitsForScroll)
    stage.stands(on: nil)
    #expect(!stage.waitsForScroll && !stage.isScrolled)
}

/// A jug that shows, has found its level and only idles, on a screen whose scrolling the test tells.
@MainActor private func idling(on scroll: JugScroll) async throws -> (stage: JugStage, window: UIWindow, canvas: JugCanvasView) {
    let stage = JugStage()
    stage.dayChanged(from: emptyDay, to: someDay)
    _ = try #require(await stage.load())
    stage.stands(on: scroll)
    let (window, canvas) = try shown(stage)
    await wait(upTo: 30) { stage.hasDrawn && stage.rate == JugStage.idleRate && stage.fill == 3_150.0 / 4_000 }
    #expect(stage.hasDrawn && stage.currentMove == JugDirector.idle && stage.fill == 3_150.0 / 4_000)
    #expect(canvas.isRunning && canvas.rest == nil)
    return (stage, window, canvas)
}

@MainActor @Test func anIdlingJugIsNotDrawnWhileItsScreenScrollsAndGoesOnFromWhereItStopped() async throws {
    let scroll = JugScroll()
    let (stage, window, canvas) = try await idling(on: scroll)
    defer { window.isHidden = true }
    // Standing on a screen at rest it is drawn, frame after frame.
    let atRest = canvas.asks
    await wait { canvas.asks >= atRest + 10 }
    #expect(canvas.asks >= atRest + 10)

    // A finger comes down. A blink that has begun ends first; then the clock stands.
    scroll.set(moving: true)
    await wait { canvas.rest == .scrolling }
    #expect(canvas.rest == .scrolling && !canvas.isRunning)
    let asks = canvas.asks, advances = stage.advances, poses = stage.poses, played = stage.played
    let waters = stage.waterWrites
    try await Task.sleep(for: .milliseconds(700))
    // Nothing was drawn, and nothing was worked out: not one frame in seven tenths of a second.
    #expect(canvas.asks == asks)
    #expect(stage.advances == advances && stage.poses == poses && stage.waterWrites == waters && stage.played == played)
    // This is a wait, not a failure: the model is kept, the still picture stays away, and being
    // told to look again changes nothing while the scroll lasts.
    #expect(stage.phase == .ready && stage.hasDrawn && stage.root != nil)
    canvas.wake()
    canvas.tintColorDidChange()
    #expect(canvas.rest == .scrolling && !canvas.isRunning && canvas.asks == asks)

    // The scroll stops: the clock runs at once, and the idle goes on from the moment it stopped at.
    let stopped = ContinuousClock.now
    scroll.set(moving: false)
    #expect(canvas.isRunning && canvas.rest == nil)
    await wait { stage.advances >= advances + 8 }
    let since = seconds(ContinuousClock.now - stopped)
    #expect(stage.advances >= advances + 8)
    #expect(canvas.asks >= asks + 8)
    // Had the idle jumped ahead by the time the scroll took, it would have been moved on by those
    // seven tenths of a second as well. It was moved on by no more than the time since the scroll stopped.
    #expect(stage.played - played <= since + 0.1)
    #expect(stage.currentMove == JugDirector.idle)
}

@MainActor @Test func aPourOrAWaveCarriesOnWhileTheScreenScrollsAndTheJugWaitsOnceItIsOver() async throws {
    let scroll = JugScroll()
    let (stage, window, canvas) = try await idling(on: scroll)
    defer { window.isHidden = true }

    // A glass is poured while the screen is on its way: every moment of it is drawn.
    scroll.set(moving: true)
    await wait { canvas.rest == .scrolling }
    #expect(canvas.rest == .scrolling)
    var asks = canvas.asks, advances = stage.advances
    var more = someDay
    more.millilitres = 3_650
    stage.dayChanged(from: someDay, to: more)
    #expect(canvas.isRunning && canvas.rest == nil)
    #expect(stage.currentMove == JugDirector.glassMove && stage.rate == JugStage.livelyRate)
    await wait(upTo: 30) { canvas.rest == .scrolling }
    // Over, and only then the jug waits: at the new level, idling, with every frame it worked out drawn.
    #expect(canvas.rest == .scrolling && !canvas.isRunning)
    #expect(stage.fill == 3_650.0 / 4_000 && stage.currentMove == JugDirector.idle)
    let poured = canvas.asks - asks
    #expect(poured > 30, "a pour takes more than half a second of frames, \(poured) were drawn")
    #expect(poured == stage.advances - advances)
    asks = canvas.asks
    try await Task.sleep(for: .milliseconds(300))
    #expect(canvas.asks == asks)

    // A wave that began before the scroll is not cut off by it either.
    scroll.set(moving: false)
    #expect(canvas.isRunning)
    stage.tapped()
    await wait { stage.currentMove == JugDirector.tapMove && canvas.asks > asks + 3 }
    asks = canvas.asks
    advances = stage.advances
    scroll.set(moving: true)
    #expect(canvas.isRunning && canvas.rest == nil)
    await wait(upTo: 30) { canvas.rest == .scrolling }
    #expect(canvas.rest == .scrolling && stage.currentMove == JugDirector.idle)
    let waved = canvas.asks - asks
    #expect(waved > 10, "the rest of the wave was drawn, \(waved) frames")
    #expect(waved == stage.advances - advances)
    // And after the scroll the idle is drawn again.
    asks = canvas.asks
    scroll.set(moving: false)
    await wait { canvas.asks >= asks + 10 }
    #expect(canvas.asks >= asks + 10 && canvas.isRunning)
}

@MainActor @Test(arguments: [JugFault.layer, .renderer, .drawable])
func aJugThePhoneCannotDrawFailsTheSameWhileItsScreenScrolls(_ fault: JugFault) async throws {
    // The same three failures as above, on a screen that is being scrolled from before the jug is
    // there: asked as often, the still picture once and for good, and the scroll's end wakes nothing.
    let scroll = JugScroll()
    scroll.set(moving: true)
    let stage = JugStage()
    stage.injected = fault
    stage.dayChanged(from: emptyDay, to: someDay)
    _ = try #require(await stage.load())
    stage.stands(on: scroll)
    let (window, canvas) = try shown(stage)
    defer { window.isHidden = true }
    await wait { stage.phase == .failed }
    #expect(canvas.asks == (fault == .drawable ? 3 : 1))
    await expectTheStillPictureForGood(stage, canvas)
    // Never taken for a jug that waits for the scroll.
    #expect(canvas.rest == .cannotDraw && !stage.waitsForScroll)
    let asks = canvas.asks
    scroll.set(moving: false)
    scroll.set(moving: true)
    scroll.set(moving: false)
    try await Task.sleep(for: .milliseconds(200))
    #expect(canvas.asks == asks && !canvas.isRunning && canvas.rest == .cannotDraw)
    #expect(stage.phase == .failed && !stage.hasDrawn)
}

@MainActor @Test func aJugThatWaitsForAScrollHasNotFailedAndFailsAsBeforeWhenAFrameIsOwed() async throws {
    let scroll = JugScroll()
    let (stage, window, canvas) = try await idling(on: scroll)
    defer { window.isHidden = true }
    scroll.set(moving: true)
    await wait { canvas.rest == .scrolling }
    #expect(canvas.rest == .scrolling)
    // From now on the layer has no picture to draw into. The jug waits and asks for none, so it
    // does not find out, and nothing about it says "failed".
    stage.injected = .drawable
    let asks = canvas.asks
    try await Task.sleep(for: .milliseconds(300))
    #expect(canvas.asks == asks && canvas.rest == .scrolling)
    #expect(stage.phase == .ready && stage.hasDrawn && stage.root != nil)
    // A frame is owed in the middle of the scroll (the jug's size changed): it is asked for at once,
    // and again a frame later, and after that second miss in a row the still picture is back for
    // good. Two asks, as without a scroll; the scroll put nothing off.
    stage.redraw()
    #expect(canvas.isRunning && canvas.rest == nil)
    await wait { stage.phase == .failed }
    #expect(canvas.asks == asks + 2)
    await expectTheStillPictureForGood(stage, canvas)
    #expect(canvas.rest == .cannotDraw)
    let after = canvas.asks
    scroll.set(moving: false)
    try await Task.sleep(for: .milliseconds(200))
    #expect(canvas.asks == after && !canvas.isRunning && canvas.rest == .cannotDraw)
}

@MainActor @Test func aFrameThatThrowsAfterAScrollBringsTheStillPictureBack() async throws {
    let scroll = JugScroll()
    let (stage, window, canvas) = try await idling(on: scroll)
    defer { window.isHidden = true }
    scroll.set(moving: true)
    await wait { canvas.rest == .scrolling }
    // Drawing will throw. Nothing is drawn while the jug waits, so nothing throws yet.
    stage.injected = .frame
    let asks = canvas.asks
    try await Task.sleep(for: .milliseconds(200))
    #expect(canvas.asks == asks && stage.phase == .ready && stage.hasDrawn)
    // The first frame after the scroll throws: one ask, and the still picture for good.
    scroll.set(moving: false)
    await wait { stage.phase == .failed }
    #expect(canvas.asks == asks + 1)
    await expectTheStillPictureForGood(stage, canvas)
    #expect(canvas.rest == .cannotDraw)
}
