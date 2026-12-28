import Foundation

/// The jug's body moves, by the names the moves file gives them. `idle` is where every move that
/// ends hands back to; `walk`, `dance`, `sleep` and `thirsty` loop until another move is asked for.
enum JugMove: String, CaseIterable, Sendable {
    case idle = "Idle", walk = "Walk", dance = "Dance", jump = "Jump", hello = "Hello", cheer = "Cheer"
    case pour = "Pour", bounce = "Boing", sleep = "Sleep", thirsty = "Thirsty"
}

/// What the jug's face wears while no move brings an expression of its own.
enum JugExpression: String, CaseIterable, Sendable {
    case open = "Open", happy = "Happy", asleep = "Asleep", sleepy = "Sleepy", wide = "Wide", sad = "Sad"
    case focus = "Focus"
}

/// A move asked for from outside. Every cue is a new value, so handing one to `JugCharacterView`
/// starts its move, also when it is the same move as the last one.
struct JugCue: Equatable, Sendable {
    var move: JugMove
    /// The move to go on with once `move` has ended (a looping one stays). Nil: idle.
    var then: JugMove?
    private var id = UUID()

    init(_ move: JugMove, then: JugMove? = nil) {
        self.move = move
        self.then = then
    }
}

/// Decides what the jug is doing from moment to moment: which move its body plays, what its face
/// wears, where its eyes look and how full it is. Tell it what happened and how much time has
/// passed; it answers with a pose. It knows nothing about drawing, so it runs the same in tests.
///
/// Three things run at once, each on its own joints: a body move (idle unless something else was
/// asked for), an expression (with blinks), and the idle glance of the eyes.
struct JugDirector: Sendable {
    /// What to show now.
    struct Frame: Equatable, Sendable {
        /// One transform per joint, in `JugClipLibrary.jointNames` order.
        var joints: [JugTransform]
        /// Blend shape weights for the water, in `JugWaterShapes.shapes` order.
        var water: [Float]
    }

    static let idle = "Idle"
    static let open = "Open"
    /// The move for one more glass, for the glass that reaches the goal, and for a tap on the jug.
    static let glassMove = "Boing"
    static let goalMove = "Cheer"
    static let tapMove = "Hello"

    let library: JugClipLibrary
    /// The expression worn while no move asks for one.
    var mood = JugDirector.open {
        didSet { if reduceMotion { settle() } }
    }
    /// Where the eyes look instead of glancing about: x toward the viewer's right, y up, each -1...1
    /// (the edge of the eye; anything further is pulled back onto that circle). Nil: the idle glance.
    var gaze: SIMD2<Float>? {
        didSet { if reduceMotion { settle() } }
    }
    /// With reduced motion the jug stands still. The level and the expression still change, at once.
    var reduceMotion = false {
        didSet { if reduceMotion { settle() } }
    }

    private struct Playing: Sendable {
        var clip: JugClip
        var time: Float
    }

    private var move: Playing
    /// The move that follows the one playing, instead of idle.
    private var following: String?
    /// The move being left, still fading out under the new one.
    private var leaving: Playing?
    private var blend: Float = 1
    private var expression = JugDirector.open
    /// 0: eyes simply open. 1: the expression is fully on.
    private var worn: Float = 1
    /// Seconds into a blink, while one runs.
    private var blink: Float?
    private var gazeTime: Float = 0
    /// Where the eyes are turned to while a gaze is asked for, and how much of it shows (0: the
    /// idle glance alone, 1: the asked direction alone).
    private var aim = SIMD2<Float>.zero
    private var aimed: Float = 0
    private(set) var fill: Float
    private var targetFill: Float
    private var sloshAge: Float?
    private var sloshSize: Float = 0
    private var rippleTime: Float = 0

    /// Seconds for one move to give way to the next.
    private static let crossfade: Float = 0.18
    /// The eyes: seconds to turn to an asked direction, to follow it as it moves, and to let go of it.
    private static let aimOn: Float = 0.14, aimFollow: Float = 0.06, aimOff: Float = 0.3
    /// How far the pupils turn at the edge of the eye, in radians (the model's `LOOK_YAW`, `LOOK_PITCH`).
    private static let lookYaw: Float = 45 * .pi / 180, lookPitch: Float = 42 * .pi / 180
    /// A stalled frame may not skip through a move: time advances by at most this much at once.
    private static let longestStep: Float = 0.1

    /// Nil when the library has no idle move to stand in.
    init?(library: JugClipLibrary, progress: Float) {
        guard let idle = library.clips[Self.idle], idle.layer == .body else { return nil }
        self.library = library
        move = Playing(clip: idle, time: 0)
        fill = Self.level(progress, in: library)
        targetFill = fill
    }

    /// The share of the day's water goal that has been drunk, 0...1.
    static func progress(millilitres: Int, goal: Int) -> Float {
        goal > 0 ? min(max(Float(millilitres) / Float(goal), 0), 1) : 0
    }

    var currentMove: String { move.clip.name }
    /// Seconds into the move that is playing.
    var moveTime: Float { move.time }
    var currentExpression: String { expression }
    var isBlinking: Bool { blink != nil }

    /// The day's water changed: the level follows, and more water is worth a reaction.
    mutating func waterChanged(from old: Int, to new: Int, goal: Int) {
        setProgress(Self.progress(millilitres: new, goal: goal))
        guard new > old else { return }
        play(old < goal && new >= goal ? Self.goalMove : Self.glassMove)
    }

    /// Moves the water toward a level. Unanimated, it is there at once (for the first frame).
    mutating func setProgress(_ progress: Float, animated: Bool = true) {
        let target = Self.level(progress, in: library)
        guard animated, !reduceMotion else {
            targetFill = target
            fill = target
            sloshAge = nil
            return
        }
        guard target != targetFill else { return }
        sloshSize = min(1, max(0.3, abs(target - targetFill) * 6)) * (target > targetFill ? 1 : -1)
        sloshAge = 0
        targetFill = target
    }

    /// Starts a body move. A move that does not loop hands on to `next` when it ends, or back to idle.
    mutating func play(_ name: String, then next: String? = nil) {
        guard !reduceMotion, let clip = library.clips[name], clip.layer == .body else { return }
        following = next
        if clip.loops, clip.name == move.clip.name { return }
        leaving = move
        move = Playing(clip: clip, time: 0)
        blend = 0
    }

    /// Lets `seconds` pass and returns what to show.
    mutating func advance(by seconds: Float) -> Frame {
        let step = min(max(seconds, 0), Self.longestStep)
        guard !reduceMotion, step > 0 else { return frame() }
        advanceBody(step)
        advanceFace(step)
        advanceGaze(step)
        advanceWater(step)
        return frame()
    }

    // MARK: Body

    private mutating func advanceBody(_ step: Float) {
        move.time += step
        if !move.clip.loops, move.time >= library.duration(of: move.clip), move.clip.name != Self.idle {
            play(following ?? Self.idle)
        }
        guard leaving != nil else { return }
        leaving?.time += step
        blend += step / Self.crossfade
        if blend >= 1 {
            blend = 1
            leaving = nil
        }
    }

    // MARK: Face

    /// The expression the jug should be wearing: the move's own, or the mood.
    private var wanted: String {
        let name = move.clip.face ?? mood
        return library.clips["Face_\(name)"] != nil ? name : Self.open
    }

    private func changeTime(_ name: String) -> Float {
        library.clips["Face_\(name)"].map(library.duration(of:)) ?? 0
    }

    private mutating func advanceFace(_ step: Float) {
        let wanted = wanted
        if expression != wanted {
            // Take the old expression off (open eyes have nothing to take off), then put the new one on.
            blink = nil
            let time = changeTime(expression)
            worn = expression == Self.open || time <= 0 ? 0 : worn - step / time
            if worn <= 0 {
                expression = wanted
                worn = wanted == Self.open ? 1 : 0
            }
        } else if worn < 1 {
            let time = changeTime(expression)
            worn = time > 0 ? min(1, worn + step / time) : 1
        } else if let running = blink, let clip = library.clips["Blink_\(expression)"] {
            blink = running + step < library.duration(of: clip) ? running + step : nil
        } else {
            blink = nil
        }
    }

    private mutating func startBlink() {
        guard blink == nil, worn >= 1, expression == wanted, library.blinking.contains(expression),
              library.clips["Blink_\(expression)"] != nil else { return }
        blink = 0
    }

    // MARK: Gaze

    private mutating func advanceGaze(_ step: Float) {
        guard let clip = library.clips[library.gazeClip] else { return }
        let length = library.duration(of: clip)
        guard length > 0 else { return }
        let before = gazeTime
        let after = before + step
        // A blink starts as the glance passes one of its marked moments, also across the loop's end.
        let passed = library.blinkTimes.contains { moment in
            (before < moment && moment <= after) || (after >= length && moment <= after - length)
        }
        if passed { startBlink() }
        gazeTime = after.truncatingRemainder(dividingBy: length)
        if let gaze {
            // The first turn comes in over the glance; after that the eyes follow the point.
            aim = aimed > 0 ? aim + (Self.onCircle(gaze) - aim) * (1 - exp(-step / Self.aimFollow)) : Self.onCircle(gaze)
            aimed = min(1, aimed + step / Self.aimOn)
        } else {
            aimed = max(0, aimed - step / Self.aimOff)
        }
    }

    private static func onCircle(_ direction: SIMD2<Float>) -> SIMD2<Float> {
        let length = (direction * direction).sum().squareRoot()
        return length > 1 ? direction / length : direction
    }

    /// The turn of a pupil's aim joint that looks `direction` (x right, y up, inside the unit circle):
    /// the model's own gaze, a yaw about the joint's z axis after a pitch about its x axis.
    static func look(_ direction: SIMD2<Float>) -> SIMD4<Float> {
        let aim = onCircle(direction)
        let yaw = aim.x * lookYaw / 2, pitch = aim.y * lookPitch / 2
        return SIMD4(cos(yaw) * sin(pitch), sin(yaw) * sin(pitch), sin(yaw) * cos(pitch), cos(yaw) * cos(pitch))
    }

    // MARK: Water

    private static func level(_ progress: Float, in library: JugClipLibrary) -> Float {
        min(max(progress, 0), 1) * library.water.designFill
    }

    private mutating func advanceWater(_ step: Float) {
        fill += (targetFill - fill) * (1 - exp(-step / 0.28))
        if abs(targetFill - fill) < 0.0005 { fill = targetFill }
        rippleTime += step
        if let age = sloshAge { sloshAge = age + step < 2.5 ? age + step : nil }
    }

    private var slosh: Float {
        guard let age = sloshAge else { return 0 }
        return sloshSize * exp(-age / 0.45) * sin(2 * .pi * 1.7 * age)
    }

    /// The waterline keeps the lazy S of the brand art and breathes a little.
    private var ripple: Float { reduceMotion ? 0.9 : 0.88 + 0.12 * sin(2 * .pi * rippleTime / 5.5) }

    // MARK: Pose

    /// Stands the jug still: idle, the wanted expression fully on, eyes ahead, water at its level.
    private mutating func settle() {
        if let idle = library.clips[Self.idle] { move = Playing(clip: idle, time: 0) }
        following = nil
        leaving = nil
        blend = 1
        gazeTime = 0
        settleFace()
        fill = targetFill
        sloshAge = nil
    }

    /// Puts the wanted expression fully on and the eyes where they are asked to look, at once, and
    /// leaves the body as it is: for a pose that is held still.
    mutating func settleFace() {
        expression = wanted
        worn = 1
        blink = nil
        aim = gaze.map(Self.onCircle) ?? .zero
        aimed = gaze == nil ? 0 : 1
    }

    private func frame() -> Frame {
        var pose = library.rest
        if let leaving {
            library.sample(leaving.clip, at: leaving.time, into: &pose)
            // Ease in and out, so the hand-over has no visible start or stop.
            library.sample(move.clip, at: move.time, into: &pose, weight: blend * blend * (3 - 2 * blend))
        } else {
            library.sample(move.clip, at: move.time, into: &pose)
        }
        if let blink, let clip = library.clips["Blink_\(expression)"] {
            library.sample(clip, at: blink, into: &pose)
        } else if let clip = library.clips["Face_\(expression)"] {
            library.sample(clip, at: worn * library.duration(of: clip), into: &pose)
        }
        if let clip = library.clips[library.gazeClip] {
            library.sample(clip, at: gazeTime, into: &pose)
        }
        if aimed > 0 {
            let turn = Self.look(aim), amount = aimed * aimed * (3 - 2 * aimed)
            for joint in library.joints(of: .gaze) {
                var asked = library.rest[joint]
                asked.rotation = turn
                pose[joint] = pose[joint].mixed(with: asked, amount)
            }
        }
        return Frame(joints: pose, water: library.water.weights(fill: fill, slosh: slosh, ripple: ripple))
    }
}
