import Foundation
import simd
import Testing
@testable import Daily_Challenge

/// The moves the app ships: from the app bundle when the tests are hosted in the app, else from the
/// source folder beside this one.
private func bundledMoves() throws -> JugClipLibrary {
    let url = Bundle.main.url(forResource: "JugClips", withExtension: "bin")
        ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("DailyChallenge/Jug/JugClips.bin")
    return try JugClipLibrary(data: Data(contentsOf: url))
}

private func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ tolerance: Float = 1e-4) -> Bool {
    let d = a - b
    return (d * d).sum().squareRoot() <= tolerance
}

/// Two rotations are the same turn when their quaternions match up to sign.
private func sameTurn(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ tolerance: Float = 1e-4) -> Bool {
    abs(abs((a * b).sum()) - 1) <= tolerance
}

private func close(_ a: JugTransform, _ b: JugTransform) -> Bool {
    close(a.translation, b.translation) && sameTurn(a.rotation, b.rotation) && close(a.scale, b.scale)
}

/// Runs the director for `seconds` at 60 frames a second and returns the last frame.
@discardableResult
private func run(_ director: inout JugDirector, seconds: Float, each: (JugDirector, JugDirector.Frame) -> Void = { _, _ in })
    -> JugDirector.Frame {
    var frame = director.advance(by: 0)
    for _ in 0..<Int((seconds * 60).rounded()) {
        frame = director.advance(by: 1.0 / 60)
        each(director, frame)
    }
    return frame
}

// MARK: The moves file

@Test func theBundledMovesLoadWithEveryJointInExactlyOneLayer() throws {
    let moves = try bundledMoves()
    #expect(moves.fps == 30)
    #expect(moves.jointNames.count == 50)
    #expect(moves.rest.count == 50)
    #expect(moves.clips.count == 23)
    #expect(moves.joints(of: .body).count == 18)
    #expect(moves.joints(of: .face).count == 30)
    #expect(moves.joints(of: .gaze).count == 2)
    let owned = JugLayer.allCases.flatMap(moves.joints(of:)).sorted()
    #expect(owned == Array(0..<50))
    #expect(moves.clips[JugDirector.idle]?.loops == true)
    #expect(moves.clips[moves.gazeClip]?.layer == .gaze)
    for name in [JugDirector.glassMove, JugDirector.goalMove, JugDirector.tapMove] {
        #expect(moves.clips[name]?.layer == .body, "\(name)")
        #expect(moves.clips[name]?.loops == false, "\(name)")
    }
    for name in moves.expressions { #expect(moves.clips["Face_\(name)"]?.layer == .face, "\(name)") }
    for name in moves.blinking { #expect(moves.clips["Blink_\(name)"]?.layer == .face, "\(name)") }
    #expect(moves.parents.count == 50)
    #expect(moves.water.rows == 37)
    #expect(moves.water.columns == 72)
    #expect(moves.water.levels.count == 129)
    // The glass turns with the body: root, cog, spin, body.
    #expect(moves.water.chain.map { moves.jointNames[$0] } == ["root", "cog", "spin", "body"])
}

/// Values printed by the model's build (jug-3d `tools/export_app_assets.py`, JugGolden.json): if the
/// file or the reader drifts from the model, these stop matching.
@Test func samplesMatchTheModelBuild() throws {
    let moves = try bundledMoves()
    let expected: [(String, Int, String, [Float])] = [
        ("Idle", 0, "root", [0, 0, 0, 0.707107, 0, 0, 0.707107, 1, 1, 1]),
        ("Idle", 40, "foot_L", [0.02, 0.0342, 0, 0.092296, 0.701057, 0.701057, -0.092296, 1, 1, 1]),
        ("Walk", 8, "foot_L", [0.02, 0.03432, -0.00456, 0.110965, 0.696192, 0.700604, -0.110266, 1, 1, 1]),
        ("Jump", 14, "foot_L", [0.02, 0.071349, 0, 0.1065, 0.573212, 0.808944, -0.075465, 1, 1, 1]),
        ("Cheer", 21, "foot_L", [0.04144, 0.08973, 0, -0.236019, 0.549193, 0.716364, -0.359866, 1, 1, 1]),
        ("Pour", 26, "foot_L", [0.02, 0.037321, 0, 0.102856, 0.610394, 0.781269, -0.08036, 1, 1, 1]),
        ("Eyes_LookAround", 60, "pupil_aim_L", [0, 0, 0, -0.003024, -0.000289, 0.095099, 0.995463, 1, 1, 1]),
        ("Face_Happy", 6, "eye_L", [-0.017798, 0.019572, 0.051616, -0.078254, 0.80215, 0.570223, 0.158985, 1, 1, 1]),
    ]
    for (name, frame, joint, v) in expected {
        let clip = try #require(moves.clips[name])
        let index = try #require(moves.jointNames.firstIndex(of: joint))
        var pose = moves.rest
        moves.sample(clip, at: Float(frame) / moves.fps, into: &pose)
        let want = JugTransform(translation: SIMD3(v[0], v[1], v[2]), rotation: SIMD4(v[3], v[4], v[5], v[6]),
                                scale: SIMD3(v[7], v[8], v[9]))
        #expect(close(pose[index], want), "\(name) frame \(frame) \(joint): \(pose[index])")
    }
}

@Test func timeBetweenSamplesBlendsLoopsWrapAndOtherMovesHoldTheirEnds() throws {
    let moves = try bundledMoves()
    let walk = try #require(moves.clips["Walk"])
    let foot = try #require(moves.jointNames.firstIndex(of: "foot_L"))
    func pose(_ clip: JugClip, _ time: Float) -> [JugTransform] {
        var pose = moves.rest
        moves.sample(clip, at: time, into: &pose)
        return pose
    }
    let a = pose(walk, 8 / 30), b = pose(walk, 9 / 30), between = pose(walk, 8.5 / 30)
    #expect(close(between[foot].translation, (a[foot].translation + b[foot].translation) / 2, 1e-5))
    #expect(a[foot] != b[foot])
    // A loop comes round to where it started; time before zero counts back from its end.
    let length = moves.duration(of: walk)
    #expect(close(pose(walk, 0.3 + 2 * length)[foot], pose(walk, 0.3)[foot]))
    #expect(close(pose(walk, 0.3 - length)[foot], pose(walk, 0.3)[foot]))
    // A move that does not loop holds its first and last sample.
    let jump = try #require(moves.clips["Jump"])
    #expect(pose(jump, -1) == pose(jump, 0))
    #expect(pose(jump, moves.duration(of: jump) + 5) == pose(jump, moves.duration(of: jump)))
}

@Test func aMoveTouchesOnlyTheJointsOfItsLayer() throws {
    let moves = try bundledMoves()
    let marker = JugTransform(translation: SIMD3(9, 9, 9), rotation: SIMD4(0, 0, 0, 1), scale: .one)
    for (clipName, layer) in [("Cheer", JugLayer.body), ("Face_Happy", .face), ("Eyes_LookAround", .gaze)] {
        let clip = try #require(moves.clips[clipName])
        var pose = [JugTransform](repeating: marker, count: moves.jointNames.count)
        moves.sample(clip, at: 0.1, into: &pose)
        let own = Set(moves.joints(of: layer))
        for joint in pose.indices {
            #expect((pose[joint] == marker) == !own.contains(joint), "\(clipName) \(moves.jointNames[joint])")
        }
    }
}

/// Values printed by the model's build (jug-3d `tools/export_water.py --golden`): the inside of the
/// glass as the model's own source works it out.
@Test func theVesselMatchesTheModelBuild() throws {
    let vessel = try bundledMoves().water
    #expect(abs(vessel.brim - 0.055397) < 1e-6)
    #expect(abs(vessel.floor - -0.0554) < 1e-6)
    #expect(close(vessel.spout, SIMD3(-0.07076, 0.07714, 0), 1e-6))
    #expect(vessel.spoutColumn == 0)
    #expect(vessel.lowColumn == 36)
    #expect(vessel.up == SIMD3(0, 0, 1))
    let points: [(Int, Int, SIMD3<Float>)] = [
        (0, 0, SIMD3(0, -0.05631, 0)), (9, 0, SIMD3(-0.039817, -0.039817, 0)), (18, 18, SIMD3(-0.016641, 0, 0.053795)),
        (26, 36, SIMD3(0.043136, 0.036195, 0)), (30, 0, SIMD3(-0.043847, 0.051941, 0)),
        (36, 0, SIMD3(-0.069983, 0.077011, 0)), (36, 36, SIMD3(0.037132, 0.055797, 0)),
        (36, 18, SIMD3(-0.020524, 0.060508, 0.031094)),
    ]
    for (row, column, want) in points {
        #expect(close(vessel.point(row: row, column: column), want, 2e-6), "row \(row) column \(column)")
    }
    let levels: [(Int, Float)] = [(0, -0.0554), (1, -0.049527), (16, -0.030362), (64, 0.001512), (127, 0.054004),
                                  (128, 0.055397)]
    for (index, want) in levels { #expect(abs(vessel.levels[index] - want) < 2e-6, "level \(index)") }
    // The lowest point of the rim is at the handle's side, and a full jug stands just under it.
    let rim = (0..<vessel.columns).map { vessel.point(row: vessel.rows - 1, column: $0).y }
    #expect(rim.min() == rim[vessel.lowColumn])
    #expect(rim.max() == rim[vessel.spoutColumn])
    #expect(abs(vessel.clearance - 0.0004) < 1e-6)
    // The vessel's space is the model's turned upright by the skeleton's root, with its middle in the
    // belly's. The pose the moves call rest is the idle loop's first: all but upright.
    let moves = try bundledMoves()
    let root = JugDirector.place(moves.rest, along: Array(vessel.chain.prefix(1))) * SIMD4<Float>(0, 1, 0, 0)
    #expect(close(SIMD3(root.x, root.y, root.z), vessel.up, 1e-5))
    #expect(close(JugDirector.side(of: moves), SIMD3(1, 0, 0), 1e-5))
    let place = JugDirector.place(moves.rest, along: vessel.chain)
    #expect(close(SIMD3(place.columns.3.x, place.columns.3.y, place.columns.3.z), SIMD3(0, 0, 0.110), 1e-5))
    let up = place * SIMD4<Float>(0, 1, 0, 0)
    #expect(close(SIMD3(up.x, up.y, up.z), vessel.up, 0.02))
}

@Test func aFileThatIsNotTheMovesIsRefused() throws {
    #expect(throws: JugClipLibrary.Failure.notAJugFile) { try JugClipLibrary(data: Data("not a jug".utf8)) }
    #expect(throws: JugClipLibrary.Failure.notAJugFile) { try JugClipLibrary(data: Data()) }
    var newer = Data("JUGC".utf8)
    newer.append(contentsOf: [9, 0, 0, 0, 2, 0, 0, 0, 0x7B, 0x7D, 0x20, 0x20])
    #expect(throws: JugClipLibrary.Failure.unsupportedVersion(9)) { try JugClipLibrary(data: newer) }
    let url = Bundle.main.url(forResource: "JugClips", withExtension: "bin")
        ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("DailyChallenge/Jug/JugClips.bin")
    let whole = try Data(contentsOf: url)
    // Cut short in the samples: the header still reads, the samples it names are gone.
    #expect(throws: JugClipLibrary.Failure.self) { try JugClipLibrary(data: whole.prefix(whole.count / 2 & ~3)) }
    #expect(throws: JugClipLibrary.Failure.self) { try JugClipLibrary(data: whole.prefix(40)) }
}

@Test func movesWhoseWaterDoesNotAddUpAreRefused() throws {
    let url = Bundle.main.url(forResource: "JugClips", withExtension: "bin")
        ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("DailyChallenge/Jug/JugClips.bin")
    let whole = try Data(contentsOf: url)
    let headerEnd = 12 + Int(whole[8]) + Int(whole[9]) << 8 + Int(whole[10]) << 16 + Int(whole[11]) << 24
    let untouched = try #require(JSONSerialization.jsonObject(with: whole[12..<headerEnd]) as? [String: Any])
    let described = try #require(untouched["water"] as? [String: Any])
    /// The bundled file with one entry of its water description replaced, and one number of its
    /// samples (counted from `described[table]`) set.
    func moves(water key: String? = nil, _ value: Any? = nil, table: String? = nil, at index: Int = 0,
               to number: Float = 0) throws -> Data {
        var header = untouched
        var water = described
        if let key { water[key] = value }
        header["water"] = water
        let text = try JSONSerialization.data(withJSONObject: header)
        var file = whole.prefix(8)
        file.append(contentsOf: (0..<4).map { UInt8(text.count >> ($0 * 8) & 0xFF) })
        var samples = Data(whole[headerEnd...])
        if let table {
            let offset = try #require(described[table] as? Int)
            let bits = number.bitPattern
            for byte in 0..<4 { samples[(offset + index) * 4 + byte] = UInt8(bits >> (byte * 8) & 0xFF) }
        }
        return file + text + samples
    }
    func refused(_ why: String, _ file: Data) {
        #expect(throws: JugClipLibrary.Failure.damaged(why)) { try JugClipLibrary(data: file) }
    }
    // Rewriting the header alone changes nothing: the file still reads.
    #expect(try JugClipLibrary(data: moves()).water == bundledMoves().water)

    refused("the water's vessel has no grid or no levels", try moves(water: "levelCount", 1))
    refused("the water's vessel has no grid or no levels", try moves(water: "rows", 2))
    refused("the water's vessel names a place it does not have", try moves(water: "spoutColumn", 72))
    refused("the water's vessel names a place it does not have", try moves(water: "spout", [0, 0]))
    refused("the water's vessel turns with a joint the moves do not have", try moves(water: "joint", "lid"))
    refused("the water's up is not a direction", try moves(water: "up", [0, 0, 2]))
    refused("the water's levels do not rise from the floor to the brim", try moves(water: "brim", 0.05))
    refused("the water's levels do not rise from the floor to the brim", try moves(water: "floor", -0.05))
    // The samples themselves: a level out of order, a column that dips, a direction that is none.
    let level = try #require(described["levelCount"] as? Int) / 2
    refused("the water's levels do not rise from the floor to the brim", try moves(table: "levels", at: level, to: -0.05))
    let columns = try #require(described["columns"] as? Int)
    refused("a column of the water's vessel does not rise", try moves(table: "points", at: (20 * columns + 5) * 3 + 1, to: -0.05))
    refused("the water's vessel is not a surface", try moves(table: "normals", at: 300, to: 4))
    refused("the water's vessel is not a surface", try moves(table: "points", at: 300, to: .nan))
    // A table that would reach past the end of the file.
    #expect(throws: JugClipLibrary.Failure.self) { try JugClipLibrary(data: moves(water: "rows", 4_000)) }
}

// MARK: Behaviour

@Test func theJugStandsIdleWithOpenEyesAndTheDaysWater() throws {
    let moves = try bundledMoves()
    var director = try #require(JugDirector(library: moves, progress: JugDirector.progress(millilitres: 2_000, goal: 4_000)))
    #expect(director.currentMove == JugDirector.idle)
    #expect(director.currentExpression == JugDirector.open)
    #expect(director.fill == 0.5)
    let first = director.advance(by: 0)
    #expect(first.joints.count == 50)
    #expect(!first.water.isEmpty)
    #expect(first.spill.count == JugSpill.pieces)
    // Idle is not a statue: a second later the body has moved.
    let later = run(&director, seconds: 1)
    #expect(later.joints != first.joints)
    // Past the goal the share goes on counting; the jug itself is never fuller than full.
    #expect(JugDirector.progress(millilitres: 5_000, goal: 4_000) == 1.25)
    #expect(try #require(JugDirector(library: moves, progress: 1.25)).fill == 1)
    #expect(JugDirector.progress(millilitres: -5, goal: 4_000) == 0)
    #expect(JugDirector.progress(millilitres: 100, goal: 0) == 0)
}

@Test func oneMoreGlassBouncesTheJugRaisesTheWaterAndHandsBackToIdle() throws {
    let moves = try bundledMoves()
    var director = try #require(JugDirector(library: moves, progress: 0))
    director.waterChanged(from: 0, to: 450, goal: 4_000)
    #expect(director.currentMove == JugDirector.glassMove)
    var faces = Set<String>()
    var levels: [Float] = []
    run(&director, seconds: 0.8) { now, _ in
        faces.insert(now.currentExpression)
        levels.append(now.fill)
    }
    #expect(faces.contains("Wide"))
    #expect(levels == levels.sorted())
    #expect(levels.last! > 0)
    run(&director, seconds: 3)
    #expect(director.currentMove == JugDirector.idle)
    #expect(director.currentExpression == JugDirector.open)
    #expect(director.fill == 450.0 / 4_000)
}

@Test func theGlassThatReachesTheGoalCheersAndLessWaterGetsNoReaction() throws {
    let moves = try bundledMoves()
    var director = try #require(JugDirector(library: moves, progress: 0.95))
    director.waterChanged(from: 3_800, to: 4_250, goal: 4_000)
    #expect(director.currentMove == JugDirector.goalMove)
    run(&director, seconds: 4)
    #expect(director.currentMove == JugDirector.idle)
    // Past the goal a glass is still a glass, and the jug is no fuller than full.
    director.waterChanged(from: 4_250, to: 4_700, goal: 4_000)
    #expect(director.currentMove == JugDirector.glassMove)
    let full = run(&director, seconds: 4)
    #expect(director.fill == 1)
    // To the brim: just under the rim's lowest point as the idling glass happens to lie.
    #expect(abs(full.water.height - moves.water.brim) < 1e-3)
    #expect(full.water.height <= moves.water.rimHeight(along: full.water.normal) - moves.water.clearance + 1e-6)
    // Taking a glass back lowers the water and nothing else.
    director.waterChanged(from: 4_700, to: 450, goal: 4_000)
    #expect(director.currentMove == JugDirector.idle)
    let dropping = run(&director, seconds: 0.2)
    #expect(director.fill < 1)
    #expect(dropping.water.height < full.water.height)
    run(&director, seconds: 4)
    #expect(director.fill == 450.0 / 4_000)
}

@Test func theEyesBlinkWhileIdleAndOpenAgainExactlyAsTheyWere() throws {
    let moves = try bundledMoves()
    var director = try #require(JugDirector(library: moves, progress: 0.4))
    let open = try #require(moves.clips["Face_Open"])
    var rested = moves.rest
    moves.sample(open, at: moves.duration(of: open), into: &rested)
    let face = moves.joints(of: .face)
    var blinks = 0, wasBlinking = false, lidsMoved = 0
    run(&director, seconds: 6) { now, frame in
        if now.isBlinking, !wasBlinking { blinks += 1 }
        wasBlinking = now.isBlinking
        if now.isBlinking {
            lidsMoved = max(lidsMoved, face.count { !close(frame.joints[$0], rested[$0]) })
        } else {
            for joint in face { #expect(frame.joints[joint] == rested[joint]) }
        }
    }
    // The idle glance marks two moments for a blink in each six-second loop, and a blink moves
    // the lids of both eyes.
    #expect(blinks == 2)
    #expect(lidsMoved >= 8)
}

@Test func withReducedMotionTheJugStandsStillAndTheLevelStillFollows() throws {
    let moves = try bundledMoves()
    var director = try #require(JugDirector(library: moves, progress: 0.2))
    run(&director, seconds: 0.7)
    director.play(JugDirector.tapMove)
    director.reduceMotion = true
    #expect(director.currentMove == JugDirector.idle)
    let still = director.advance(by: 1.0 / 60)
    director.waterChanged(from: 800, to: 1_250, goal: 4_000)
    #expect(director.currentMove == JugDirector.idle)
    #expect(director.fill == 1_250.0 / 4_000)
    let after = run(&director, seconds: 2)
    #expect(after.joints == still.joints)
    #expect(after.water != still.water)
    #expect(after == director.advance(by: 1))
    #expect(!director.isBlinking)
}

@Test func aStalledFrameDoesNotSkipThroughAMove() throws {
    let moves = try bundledMoves()
    var director = try #require(JugDirector(library: moves, progress: 0.2))
    director.play(JugDirector.tapMove)
    _ = director.advance(by: 30)
    #expect(director.currentMove == JugDirector.tapMove)
    // An unknown move, or a face or eye clip asked for as a body move, changes nothing.
    director.play("Moonwalk")
    director.play("Face_Happy")
    #expect(director.currentMove == JugDirector.tapMove)
}

@Test func everyFrameOfABusyMinuteIsDrawable() throws {
    let moves = try bundledMoves()
    var director = try #require(JugDirector(library: moves, progress: 0))
    var millilitres = 0, frames = 0
    let plan = ["Hello", "Walk", "Jump", "Dance", "Pour", "Sleep", "Thirsty", "Cheer", "Boing", "Idle"]
    for second in 0..<60 {
        if second % 6 == 1 { director.play(plan[(second / 6) % plan.count]) }
        if second % 7 == 3 {
            director.waterChanged(from: millilitres, to: millilitres + 900, goal: 4_000)
            millilitres += 900
        }
        if second == 40 {
            director.waterChanged(from: millilitres, to: 0, goal: 4_000)
            millilitres = 0
        }
        run(&director, seconds: 1) { _, frame in
            frames += 1
            for joint in frame.joints {
                let length = (joint.rotation * joint.rotation).sum().squareRoot()
                #expect(abs(length - 1) < 1e-3)
                #expect(joint.translation.x.isFinite && joint.translation.y.isFinite && joint.translation.z.isFinite)
                #expect(joint.scale.x.isFinite && joint.scale.y.isFinite && joint.scale.z.isFinite)
            }
            // The surface is a plane that faces somewhere, inside the glass and never over its rim.
            let water = frame.water
            if !water.isEmpty {
                #expect(abs(simd_length(water.normal) - 1) < 1e-3)
                #expect(water.height >= moves.water.floor)
                #expect(water.height <= moves.water.rimHeight(along: water.normal) - moves.water.clearance + 1e-6)
            }
            #expect(frame.vessel.columns.3.w == 1 && frame.vessel.columns.3.x.isFinite)
            for piece in frame.spill {
                #expect(piece.position.x.isFinite && piece.position.y.isFinite && piece.position.z.isFinite)
                #expect(piece.radius >= 0 && piece.radius < 0.02 && (0...1).contains(piece.opacity))
            }
        }
    }
    #expect(frames == 3_600)
}

// MARK: Asked for from outside

@Test func everyMoveAndExpressionAScreenCanAskForIsInTheBundledMoves() throws {
    let moves = try bundledMoves()
    let bodies = moves.clips.values.filter { $0.layer == .body }.map(\.name)
    #expect(Set(JugMove.allCases.map(\.rawValue)) == Set(bodies))
    #expect(Set(JugExpression.allCases.map(\.rawValue)) == Set(moves.expressions))
    for expression in JugExpression.allCases {
        #expect(moves.clips["Face_\(expression.rawValue)"]?.layer == .face, "\(expression)")
    }
    #expect(JugMove.bounce.rawValue == JugDirector.glassMove)
    #expect(JugMove.cheer.rawValue == JugDirector.goalMove)
    #expect(JugMove.hello.rawValue == JugDirector.tapMove)
    // A cue is a new value every time, so the same move can be asked for twice in a row.
    let cue = JugCue(.hello)
    #expect(cue == cue)
    #expect(cue != JugCue(.hello))
}

@Test func aMoveAskedForPlaysThenHandsBackToIdleOrOnToTheNextOne() throws {
    let moves = try bundledMoves()
    var director = try #require(JugDirector(library: moves, progress: 0.5))
    director.play(JugMove.jump.rawValue)
    #expect(director.currentMove == "Jump")
    var highest: Float = 0
    let carrier = try #require(moves.jointNames.firstIndex(of: "cog"))
    run(&director, seconds: 1.6) { _, frame in highest = max(highest, frame.joints[carrier].translation.y) }
    // The jump leaves the floor by about five centimetres.
    #expect(highest - moves.rest[carrier].translation.y > 0.04)
    #expect(director.currentMove == JugDirector.idle)

    director.play(JugMove.cheer.rawValue, then: JugMove.dance.rawValue)
    run(&director, seconds: 2.4)
    #expect(director.currentMove == "Dance")
    // A looping move stays until another is asked for.
    run(&director, seconds: 5)
    #expect(director.currentMove == "Dance")
    director.play(JugMove.idle.rawValue)
    #expect(director.currentMove == JugDirector.idle)
    // A move that was to follow is forgotten when another move is asked for first.
    director.play(JugMove.hello.rawValue, then: JugMove.sleep.rawValue)
    director.play(JugMove.bounce.rawValue)
    run(&director, seconds: 3)
    #expect(director.currentMove == JugDirector.idle)
}

@Test func theExpressionAskedForIsWornWheneverNoMoveBringsItsOwn() throws {
    let moves = try bundledMoves()
    var director = try #require(JugDirector(library: moves, progress: 0.5))
    director.mood = JugExpression.sleepy.rawValue
    run(&director, seconds: 0.6)
    #expect(director.currentExpression == "Sleepy")
    director.play(JugMove.cheer.rawValue)
    run(&director, seconds: 0.8)
    #expect(director.currentExpression == "Happy")
    run(&director, seconds: 3)
    #expect(director.currentMove == JugDirector.idle)
    #expect(director.currentExpression == "Sleepy")
    // With Reduce Motion the face changes at once and nothing else moves.
    director.reduceMotion = true
    let before = director.advance(by: 0)
    director.mood = JugExpression.happy.rawValue
    #expect(director.currentExpression == "Happy")
    let after = director.advance(by: 1)
    let face = Set(moves.joints(of: .face))
    #expect(face.contains { after.joints[$0] != before.joints[$0] })
    for joint in moves.jointNames.indices where !face.contains(joint) {
        #expect(after.joints[joint] == before.joints[joint])
    }
}

@Test func theEyesTurnToWhereTheyAreAskedToLookAndThenGlanceAboutAgain() throws {
    let moves = try bundledMoves()
    // The model's own gaze: 45 degrees about the aim joint's z at the right edge, 42 about its x at the top.
    #expect(sameTurn(JugDirector.look(SIMD2(1, 0)), SIMD4(0, 0, sin(.pi / 8), cos(.pi / 8))))
    #expect(sameTurn(JugDirector.look(SIMD2(0, 1)), SIMD4(sin(21 * .pi / 180), 0, 0, cos(21 * .pi / 180))))
    #expect(sameTurn(JugDirector.look(.zero), SIMD4(0, 0, 0, 1)))
    // A point beyond the edge of the eye is pulled back onto it.
    #expect(JugDirector.look(SIMD2(3, 4)) == JugDirector.look(SIMD2(0.6, 0.8)))

    let aims = moves.joints(of: .gaze)
    var director = try #require(JugDirector(library: moves, progress: 0.5))
    var glancing = director
    director.gaze = SIMD2(0.5, -0.8)
    var frame = run(&director, seconds: 0.5)
    var other = run(&glancing, seconds: 0.5)
    for joint in aims {
        #expect(sameTurn(frame.joints[joint].rotation, JugDirector.look(SIMD2(0.5, -0.8))), "\(moves.jointNames[joint])")
        #expect(frame.joints[joint].translation == moves.rest[joint].translation)
    }
    // Only the eyes' aim differs from a jug left to itself.
    for joint in moves.jointNames.indices where !aims.contains(joint) {
        #expect(frame.joints[joint] == other.joints[joint])
    }
    // A moving point is followed.
    director.gaze = SIMD2(-1, 0)
    frame = run(&director, seconds: 0.5)
    other = run(&glancing, seconds: 0.5)
    for joint in aims { #expect(sameTurn(frame.joints[joint].rotation, JugDirector.look(SIMD2(-1, 0)), 1e-3)) }
    // Let go, the eyes are back in the idle glance, exactly where it is by now.
    director.gaze = nil
    frame = run(&director, seconds: 0.5)
    other = run(&glancing, seconds: 0.5)
    #expect(frame == other)
    // With Reduce Motion the eyes are there at once.
    director.reduceMotion = true
    director.gaze = SIMD2(0, 1)
    for joint in aims {
        #expect(sameTurn(director.advance(by: 0).joints[joint].rotation, JugDirector.look(SIMD2(0, 1))))
    }
}

// MARK: Size and the still stand-in

@Test func theJugsLayoutScalesWithTheHeightOfItsSlot() {
    let standard = JugCharacterView.Layout(height: JugCharacterView.slot.height)
    #expect(standard.scale == 1)
    #expect(standard.slot == CGSize(width: 128, height: 140))
    #expect(standard.view == JugStage.viewSize)
    #expect(standard.shadow.width == JugStage.shadowWidth)

    for height in [190.0, 300.0, 340.0] as [CGFloat] {
        let layout = JugCharacterView.Layout(height: height)
        #expect(layout.slot.height == height)
        #expect(abs(layout.slot.width / layout.slot.height - 128.0 / 140) < 1e-9)
        #expect(abs(layout.view.width / layout.slot.width - 176.0 / 128) < 1e-9)
        #expect(abs(layout.view.height / layout.slot.height - 196.0 / 140) < 1e-9)
        #expect(abs(layout.shadow.width / layout.slot.width - standard.shadow.width / 128) < 1e-9)
        #expect(abs(layout.shadowOffset.height / height - standard.shadowOffset.height / 140) < 1e-9)
        #expect(abs(layout.eyes.x / height - standard.eyes.x / 140) < 1e-9)
        // The still is as wide as the slot and keeps the shape of the pictures (960 x 1240).
        #expect(layout.still.width == layout.slot.width)
        #expect(abs(layout.still.width / layout.still.height - 960.0 / 1_240) < 1e-9)
        // It covers the model's drawn area from 224 pixels below its top to 0.8 points above its
        // bottom, at 7.5 pixels a point: where the stills were cut from this stage.
        let top = layout.view.height - layout.stillLift - layout.still.height
        #expect(abs(top / layout.scale - 224 / 7.5) < 1e-6)
    }
    // A slot without a height is still a layout.
    #expect(JugCharacterView.Layout(height: 0).scale > 0)
}

@Test func aPointToLookAtBecomesADirectionFromTheEyes() {
    let layout = JugCharacterView.Layout(height: 280)
    let eyes = layout.eyes
    #expect(JugCharacterView.gaze(toward: eyes, in: layout) == .zero)
    // To the right of the jug and far away: as far right as the eyes go, and no further.
    let right = JugCharacterView.gaze(toward: CGPoint(x: eyes.x + 2_000, y: eyes.y), in: layout)
    #expect(abs(right.x - JugCharacterView.farthestLook) < 1e-5 && abs(right.y) < 1e-5)
    // Below the jug (the rows under it on Today): the screen's y grows downward, the eyes' y upward.
    let below = JugCharacterView.gaze(toward: CGPoint(x: eyes.x, y: eyes.y + 280), in: layout)
    #expect(abs(below.y + JugCharacterView.farthestLook) < 1e-5 && abs(below.x) < 1e-5)
    // A near point turns them part of the way.
    let near = JugCharacterView.gaze(toward: CGPoint(x: eyes.x - 70, y: eyes.y), in: layout)
    #expect(abs(near.x + 0.25 * JugCharacterView.farthestLook) < 1e-5)
}

@Test func theStandInPictureFollowsTheWaterInEighthsOfTheGoal() {
    func name(_ millilitres: Int, _ goal: Int = 4_000) -> String {
        JugCharacterView.Still.name(millilitres: millilitres, goal: goal)
    }
    #expect(name(0) == "JugFill0")
    // Any water at all is drawn, and only a reached goal is drawn full.
    #expect(name(1) == "JugFill1")
    #expect(name(450) == "JugFill1")
    #expect(name(2_000) == "JugFill4")
    #expect(name(2_250) == "JugFill5")
    #expect(name(3_150) == "JugFill6")
    #expect(name(3_999) == "JugFill7")
    #expect(name(4_000) == "JugFill8")
    #expect(name(5_000) == "JugFill8")
    #expect(name(1_500, 3_000) == "JugFill4")
    #expect(name(-5) == "JugFill0")
    #expect(name(100, 0) == "JugFill0")
}
