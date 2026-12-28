import Foundation
import Testing
@testable import Daily_Challenge

// Scratch only: is the file's "rest" pose simply the first frame of the standing pose?
@Test func restIsTheOpeningPose() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("DailyChallenge/Jug/JugClips.bin")
    let moves = try JugClipLibrary(data: Data(contentsOf: url))
    var director = JugDirector(library: moves, progress: 0.5)!
    let first = director.advance(by: 0)
    var rows: [(Float, Float, String)] = []
    for (index, name) in moves.jointNames.enumerated() {
        let a = moves.rest[index], b = first.joints[index]
        let d = a.translation - b.translation
        let moved = (d * d).sum().squareRoot()
        let dot = abs((a.rotation * b.rotation).sum())
        rows.append((moved * 1000, 2 * acos(min(1, dot)) * 180 / .pi, name))
    }
    rows.sort { max($0.0, $0.1) > max($1.0, $1.1) }
    for row in rows.prefix(8) { print("RESTPROBE", row.2, row.0, "mm", row.1, "deg") }
    var idleOnly: [JugTransform] = moves.rest
    if let clip = moves.clips["Idle"] { moves.sample(clip, at: 0, into: &idleOnly, weight: 1) }
    var untouched = 0
    for index in moves.jointNames.indices where idleOnly[index] == moves.rest[index] { untouched += 1 }
    print("RESTPROBE joints identical between rest and Idle at 0:", untouched, "of", moves.jointNames.count)
}
