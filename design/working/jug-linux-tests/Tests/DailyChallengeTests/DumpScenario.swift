import Foundation
import Testing
@testable import Daily_Challenge

// Scratch only (not part of the app): plays a short day through the director and writes the frames it
// produced at chosen moments, so they can be rendered on the real model outside the phone.
@Test func dumpScenarioForRendering() throws {
    guard let out = ProcessInfo.processInfo.environment["JUG_DUMP"] else { return }
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("DailyChallenge/Jug/JugClips.bin")
    let moves = try JugClipLibrary(data: Data(contentsOf: url))
    var shots: [[String: Any]] = []
    func shot(_ name: String, _ director: JugDirector, _ frame: JugDirector.Frame) {
        shots.append([
            "name": name, "move": director.currentMove, "face": director.currentExpression, "fill": director.fill,
            "joints": frame.joints.map { t in
                [t.translation.x, t.translation.y, t.translation.z, t.rotation.x, t.rotation.y, t.rotation.z,
                 t.rotation.w, t.scale.x, t.scale.y, t.scale.z]
            },
            "water": frame.water,
        ])
    }
    var director = JugDirector(library: moves, progress: JugDirector.progress(millilitres: 2_250, goal: 4_000))!
    var time: Float = 0
    var frame = director.advance(by: 0)
    shot("rest", director, JugDirector.Frame(joints: moves.rest, water: moves.water.weights(fill: 0.5)))
    func until(_ end: Float) {
        while time < end - 0.0001 {
            frame = director.advance(by: 1.0 / 60)
            time += 1.0 / 60
        }
    }
    until(0.52); shot("blink", director, frame)
    until(1.5); shot("idle", director, frame)
    director.waterChanged(from: 2_250, to: 2_700, goal: 4_000)
    until(1.60); shot("glass_handover", director, frame)
    until(1.85); shot("glass_a", director, frame)
    until(2.20); shot("glass_b", director, frame)
    until(5.0)
    director.waterChanged(from: 3_800, to: 4_250, goal: 4_000)
    until(5.55); shot("goal_a", director, frame)
    until(6.10); shot("goal_b", director, frame)
    until(9.0); shot("full_idle", director, frame)
    director.play(JugDirector.tapMove)
    until(9.9); shot("tap", director, frame)
    var empty = JugDirector(library: moves, progress: 0)!
    shot("empty", empty, empty.advance(by: 0))
    var still = JugDirector(library: moves, progress: 0.3)!
    still.reduceMotion = true
    shot("reduced_motion", still, still.advance(by: 1.0 / 60))
    let body: [String: Any] = ["joints": moves.jointNames, "shapes": moves.water.shapes, "shots": shots]
    try JSONSerialization.data(withJSONObject: body).write(to: URL(fileURLWithPath: out))
}
