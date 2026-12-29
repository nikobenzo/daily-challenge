import Foundation
import simd

// Compiled by frame_cost.sh together with the app's own JugClips.swift, JugWater.swift and
// JugDirector.swift, optimised as a release is. It runs the jug's per-frame code (the director,
// the level, the slosh, the overflow) through a busy stretch and reports what a frame costs:
// how often it asks the heap for memory, and how long it takes on this Mac.

/// The C library's hook for tools that watch the heap: called for every allocation and release.
private typealias HeapWatcher = @convention(c) (UInt32, UInt, UInt, UInt, UInt, UInt32) -> Void
private nonisolated(unsafe) var allocationsSeen = 0
private nonisolated(unsafe) var bytesSeen: UInt = 0

@main struct FrameCost {
    static func main() throws {
        guard CommandLine.arguments.count > 1 else { fatalError("usage: frame_cost <JugClips.bin>") }
        let moves = try JugClipLibrary(data: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
        guard var director = JugDirector(library: moves, progress: 0.9) else { fatalError("The moves have no idle move.") }
        var frame = JugDirector.Frame(joints: moves.rest)
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "malloc_logger") else {
            fatalError("This system's C library does not report allocations.")
        }
        let hook = symbol.assumingMemoryBound(to: HeapWatcher?.self)
        let clock = ContinuousClock()
        var frames = 0
        var worst = Duration.zero
        var spent = Duration.zero
        // The first frame takes the pose's table for its own, once; from then on it is written in place.
        director.advance(by: 1.0 / 60, into: &frame)
        func pass(_ seconds: Float, _ what: String) {
            let before = (allocationsSeen, frames, spent)
            hook.pointee = { kind, _, size, resized, _, _ in
                // 2 marks an allocation; with 4 as well it is a resize, whose new size comes third.
                guard kind & 2 != 0 else { return }
                allocationsSeen += 1
                bytesSeen += kind & 4 != 0 ? resized : size
            }
            var left = Int(seconds * 60)
            while left > 0 {
                let start = clock.now
                director.advance(by: 1.0 / 60, into: &frame)
                let took = clock.now - start
                spent += took
                if took > worst { worst = took }
                frames += 1
                left -= 1
            }
            hook.pointee = nil
            let count = frames - before.1
            let each = Double((spent - before.2).components.attoseconds) / 1e9 / Double(count)
            print(String(format: "%@ %5d frames   %3d allocations   %6.0f ns a frame",
                         what.padding(toLength: 34, withPad: " ", startingAt: 0), count, allocationsSeen - before.0, each))
        }
        pass(8, "idle, with blinks")
        director.waterChanged(from: 3_150, to: 3_600, goal: 4_000)
        pass(3, "a glass below the goal")
        director.waterChanged(from: 3_600, to: 4_050, goal: 4_000)
        pass(4, "the goal's glass: cheer and spill")
        director.waterChanged(from: 4_050, to: 4_500, goal: 4_000)
        pass(3, "a further glass: bounce and spill")
        director.play(JugDirector.tapMove)
        director.gaze = SIMD2(0.5, -0.3)
        pass(3, "a tap and a look")
        director.gaze = nil
        director.mood = "Happy"
        director.waterChanged(from: 4_500, to: 3_000, goal: 4_000)
        pass(4, "an undo below the goal")
        let mean = Double(spent.components.attoseconds) / 1e9 / Double(frames)
        let longest = Double(worst.components.attoseconds) / 1e9
        print(String(format: "all: %d frames, %d allocations (%d bytes), %.0f ns a frame on average, %.0f ns the slowest",
                     frames, allocationsSeen, Int(bytesSeen), mean, longest))
        print(String(format: "At 60 frames a second that is %.3f%% of one core of this Mac.", mean * 60 / 1e9 * 100))
        if allocationsSeen > 0 { exit(1) }
    }
}
