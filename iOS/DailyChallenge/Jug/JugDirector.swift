import Foundation
import simd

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
/// wears, where its eyes look, how full it is, how its water lies and whether any runs over. Tell
/// it what happened and how much time has passed; it answers with a pose. It knows nothing about
/// drawing, so it runs the same in tests.
///
/// Three things run at once, each on its own joints: a body move (idle unless something else was
/// asked for), an expression (with blinks), and the idle glance of the eyes. The water follows the
/// pose they make.
struct JugDirector: Sendable {
    /// What to show now.
    struct Frame: Equatable, Sendable {
        /// One transform per joint, in `JugClipLibrary.jointNames` order.
        var joints: [JugTransform]
        /// Where the glass is: vessel space (`JugVessel`) to the skeleton's.
        var vessel = matrix_identity_float4x4
        /// The water's surface in vessel space.
        var water = JugWaterSurface()
        /// The water that is running over, `JugSpill.pieces` pieces in the skeleton's space.
        var spill = [JugSpillPiece](repeating: JugSpillPiece(), count: JugSpill.pieces)
        /// The puddle a jug that has run over stands beside: where it lies on the floor (the
        /// skeleton's space) and how much of it is there, 0 (none) ... 1.
        var puddle = SIMD3<Float>.zero
        var puddleSize: Float = 0
    }

    /// How often the jug needs drawing to show what it is doing.
    enum Pace: Equatable, Sendable {
        /// Nothing changes until it is told something: draw once and wait.
        case still
        /// Only the idle loop runs: breathing, the glance, calm water.
        case idle
        /// A move, a blink, a look, or water on the move.
        case lively
    }

    static let idle = "Idle"
    static let open = "Open"
    /// The move for one more glass, for the glass that reaches the goal, and for a tap on the jug.
    static let glassMove = "Boing"
    static let goalMove = "Cheer"
    static let tapMove = "Hello"

    // MARK: Tuning (the water's own is in `JugWaterMotion` and `JugSpill`)

    /// Seconds from a glass that overflows to the water leaving the lip: as the bounce springs back,
    /// and as the cheer's jump lands.
    static let glassSpillDelay: Float = 0.2
    static let goalSpillDelay: Float = 1.07
    /// The share of the goal that makes a whole overflow (about a standard glass); less spills less.
    static let wholeSpill: Float = 0.1
    /// How much larger the drop at the lip hangs on a day that is over its goal, and the seconds it
    /// takes to swell.
    static let heavyDrop: Float = 1.42
    static let swellTime: Float = 0.3
    /// How far down the drop's own length the water lets go (metres along the drop's joint), and how
    /// far out from under it the puddle lies.
    static let dropReach: Float = 0.017
    static let puddleDrift: Float = 0.012
    /// Seconds for the puddle to spread, once the first water has landed, and to dry when the day is
    /// under its goal again.
    static let puddleTime: Float = 0.35
    private static let dropJoint = "drop"

    let library: JugClipLibrary
    /// The expression worn while no move asks for one.
    var mood = JugDirector.open {
        didSet {
            changed = true
            if still { settle() }
        }
    }
    /// Where the eyes look instead of glancing about: x toward the viewer's right, y up, each -1...1
    /// (the edge of the eye; anything further is pulled back onto that circle). Nil: the idle glance.
    var gaze: SIMD2<Float>? {
        didSet {
            changed = true
            if still { settle() }
        }
    }
    /// With reduced motion the jug stands still. The level and the expression still change, at once,
    /// and no water flies.
    var reduceMotion = false {
        didSet {
            changed = true
            if still { settle() }
        }
    }
    /// The cheapest presentation, for Low Power Mode and a hot phone: the jug stands still as with
    /// reduced motion, no water flies, and the level takes a short ease to a new place.
    var saving = false {
        didSet {
            changed = true
            if still { settle() }
        }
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
    private var water: JugWaterMotion
    private var spill = JugSpill()
    /// The day stands above its goal: the jug is full and has run over.
    private(set) var isOver = false
    /// An overflow that is due: seconds until the water leaves the lip, and how much of it.
    private var spillIn: Float?
    private var spillSize: Float = 0
    /// How large the drop at the lip hangs: 1, or `heavyDrop` on a day over its goal.
    private var swell: Float = 1
    /// The puddle beside a jug that has run over: how much of it is there, and where.
    private var puddle: Float = 0
    private var puddleAt: SIMD3<Float>
    private let drop: Int?
    /// The joints from the one the glass turns with (not included) down to the drop at the lip.
    private let dropChain: [Int]
    /// Toward the handle and level, in the skeleton's space: with `library.water.up`, the directions
    /// the water's lean is counted in.
    private let side: SIMD3<Float>
    /// Something was asked for since the last frame.
    private var changed = true
    /// Whether the frame from the last `advance` may differ from the one before it.
    private(set) var frameChanged = true

    /// Seconds for one move to give way to the next.
    private static let crossfade: Float = 0.18
    /// The eyes: seconds to turn to an asked direction, to follow it as it moves, and to let go of it.
    private static let aimOn: Float = 0.14, aimFollow: Float = 0.06, aimOff: Float = 0.3
    /// How far the pupils turn at the edge of the eye, in radians (the model's `LOOK_YAW`, `LOOK_PITCH`).
    private static let lookYaw: Float = 45 * .pi / 180, lookPitch: Float = 42 * .pi / 180
    /// A stalled frame may not skip through a move: time advances by at most this much at once.
    private static let longestStep: Float = 0.1

    /// Nil when the library has no idle move to stand in. `progress` is the share of the day's goal
    /// that has been drunk (`progress(millilitres:goal:)`).
    init?(library: JugClipLibrary, progress: Float) {
        guard let idle = library.clips[Self.idle], idle.layer == .body else { return nil }
        self.library = library
        move = Playing(clip: idle, time: 0)
        water = JugWaterMotion(share: min(max(progress, 0), 1))
        isOver = progress > 1
        swell = isOver ? Self.heavyDrop : 1
        puddle = isOver ? 1 : 0
        let hanging = library.jointNames.firstIndex(of: Self.dropJoint)
        let handle = Self.side(of: library)
        drop = hanging
        side = handle
        var chain: [Int] = []
        var joint = hanging ?? -1
        while joint >= 0, joint != library.water.chain.last {
            chain.append(joint)
            joint = library.parents[joint]
        }
        chain = joint >= 0 ? chain.reversed() : []
        dropChain = chain
        // Until water has fallen, the puddle's place is under the drop of a jug standing at rest.
        let place = Self.place(library.rest, along: library.water.chain + chain)
        puddleAt = Self.floor(under: place * SIMD4(0, Self.dropReach, 0, 1), away: -handle, up: library.water.up)
    }

    /// The point of the floor the water from `source` ends on.
    private static func floor(under source: SIMD4<Float>, away: SIMD3<Float>, up: SIMD3<Float>) -> SIMD3<Float> {
        let point = SIMD3(source.x, source.y, source.z)
        return point - up * simd_dot(point, up) + away * puddleDrift
    }

    /// Toward the handle and level, in the skeleton's space, for a jug that stands as it was built:
    /// the vessel's own x, turned as the skeleton's root is.
    static func side(of library: JugClipLibrary) -> SIMD3<Float> {
        let up = library.water.up
        let handle = turn(place(library.rest, along: Array(library.water.chain.prefix(1)))).columns.0
        let level = handle - up * simd_dot(handle, up)
        return simd_length(level) > 1e-4 ? simd_normalize(level) : SIMD3(1, 0, 0)
    }

    /// The share of the day's water goal that has been drunk: 0 with none, 1 at the goal and more
    /// than 1 beyond it. A full jug is the goal; beyond it the jug has run over.
    static func progress(millilitres: Int, goal: Int) -> Float {
        goal > 0 ? max(Float(millilitres) / Float(goal), 0) : 0
    }

    var currentMove: String { move.clip.name }
    /// Seconds into the move that is playing.
    var moveTime: Float { move.time }
    var currentExpression: String { expression }
    var isBlinking: Bool { blink != nil }
    /// The share of the jug's volume that shows now, 0 (empty) ... 1 (to the brim).
    var fill: Float { water.share }
    /// Water is running over, or about to.
    var isSpilling: Bool { spillIn != nil || spill.isActive }
    /// Low Power Mode, a hot phone or reduced motion: the jug stands still.
    private var still: Bool { reduceMotion || saving }

    /// What the drop at the lip and the puddle are on their way to: heavy and wet once a day over
    /// its goal has run over (at once where no water flies), plain and dry otherwise.
    private var heavy: Float { isOver && spillIn == nil ? Self.heavyDrop : 1 }
    private var wet: Float { isOver && spillIn == nil ? 1 : 0 }

    /// How often the jug needs drawing now.
    var pace: Pace {
        if still { return water.isMoving ? .lively : .still }
        // A blink belongs to the idle loop.
        let busy = move.clip.name != Self.idle || leaving != nil || expression != wanted || worn < 1
            || gaze != nil || aimed > 0 || water.isMoving || isSpilling || swell != heavy || puddle != wet
        return busy ? .lively : .idle
    }

    /// The day's water changed: the level follows, more water is worth a reaction, and water past
    /// the goal runs over. Less water (an entry undone) only lowers the level, and only once the day
    /// is below its goal again.
    mutating func waterChanged(from old: Int, to new: Int, goal: Int) {
        setProgress(Self.progress(millilitres: new, goal: goal))
        guard new > old, !still else { return }
        let reaches = old < goal && new >= goal
        play(reaches ? Self.goalMove : Self.glassMove)
        guard goal > 0, new > goal else { return }
        // What this glass put in above the goal is what runs out.
        spillSize = Float(new - max(old, goal)) / Float(goal) / Self.wholeSpill
        spillIn = reaches ? Self.goalSpillDelay : Self.glassSpillDelay
    }

    /// Moves the water toward the level for `progress`. Unanimated, it is there at once (for the
    /// first frame). `stirred`: the surface is thrown by the water that arrives or leaves; without,
    /// the level glides. Nothing runs over: that is for `waterChanged`.
    mutating func setProgress(_ progress: Float, animated: Bool = true, stirred: Bool = true) {
        changed = true
        isOver = progress > 1
        let share = min(max(progress, 0), 1)
        guard animated, !reduceMotion else {
            water.settle(at: share)
            swell = heavy
            puddle = wet
            return
        }
        water.pour(to: share, stirred: stirred && !saving)
    }

    /// Starts a body move. A move that does not loop hands on to `next` when it ends, or back to idle.
    mutating func play(_ name: String, then next: String? = nil) {
        guard !still, let clip = library.clips[name], clip.layer == .body else { return }
        changed = true
        following = next
        if clip.loops, clip.name == move.clip.name { return }
        leaving = move
        move = Playing(clip: clip, time: 0)
        blend = 0
    }

    /// Lets `seconds` pass and returns what to show. Makes a new frame each time; the app's own
    /// drawing uses `advance(by:into:)`.
    mutating func advance(by seconds: Float) -> Frame {
        var frame = Frame(joints: library.rest)
        advance(by: seconds, into: &frame)
        return frame
    }

    /// Lets `seconds` pass and writes what to show into `frame`, which is used again from call to
    /// call: nothing is allocated while the jug runs.
    mutating func advance(by seconds: Float, into frame: inout Frame) {
        let step = min(max(seconds, 0), Self.longestStep)
        let wasMoving = pace != .still
        if step > 0, !still {
            advanceBody(step)
            advanceFace(step)
            advanceGaze(step)
        }
        pose(into: &frame.joints)
        let place = Self.place(frame.joints, along: library.water.chain)
        let turn = Self.turn(place)
        let origin = SIMD3(place.columns.3.x, place.columns.3.y, place.columns.3.z)
        let up = library.water.up
        if step > 0 {
            water.advance(by: step, origin: origin, axis: turn.columns.1, side: side, up: up, saving: still)
            advanceSpill(step, pose: frame.joints, place: place, origin: origin)
            swell = still ? heavy : heavy + (swell - heavy) * exp(-step / Self.swellTime)
            if abs(swell - heavy) < 0.002 { swell = heavy }
            // The puddle spreads once water has reached the floor, and dries when the day is under
            // its goal again.
            let landed = !spill.isActive || spill.drops.contains { $0.flat > 0 }
            if still {
                puddle = wet
            } else if wet == 0 || landed {
                puddle = wet + (puddle - wet) * exp(-step / Self.puddleTime)
                if abs(puddle - wet) < 0.004 { puddle = wet }
            }
        }
        if let drop, swell != 1 { frame.joints[drop].scale *= swell }
        frame.vessel = place
        frame.water = water.surface(in: library.water, turn: turn, side: side)
        for index in frame.spill.indices { frame.spill[index] = spill.drops[index] }
        frame.puddle = puddleAt
        frame.puddleSize = puddle
        frameChanged = changed || (step > 0 && (wasMoving || pace != .still))
        changed = false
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
        return library.faces[name] != nil ? name : Self.open
    }

    private func changeTime(_ name: String) -> Float {
        // Written out: handing `library.duration` on as a function would box the whole library.
        guard let clip = library.faces[name] else { return 0 }
        return library.duration(of: clip)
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
        } else if let running = blink, let clip = library.blinks[expression] {
            blink = running + step < library.duration(of: clip) ? running + step : nil
        } else {
            blink = nil
        }
    }

    private mutating func startBlink() {
        guard blink == nil, worn >= 1, expression == wanted, library.blinking.contains(expression),
              library.blinks[expression] != nil else { return }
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

    /// Counts an overflow that is due down to the moment the water leaves the lip, and moves the
    /// water that is in the air.
    private mutating func advanceSpill(_ step: Float, pose: [JugTransform], place: simd_float4x4, origin: SIMD3<Float>) {
        guard !still else { return }
        var starts = false
        if let left = spillIn {
            if left > step {
                spillIn = left - step
            } else {
                spillIn = nil
                spill.start(size: spillSize)
                water.overflow()
                starts = true
            }
        }
        guard spill.isActive else { return }
        let up = library.water.up
        // The water lets go where the drop hangs, a little way down its length.
        var hanging = place
        for joint in dropChain { hanging = hanging * Self.matrix(pose[joint]) }
        let source = hanging * SIMD4(0, Self.dropReach * swell, 0, 1)
        var away = SIMD3(source.x, source.y, source.z) - origin
        away -= up * simd_dot(away, up)
        away = simd_length(away) > 1e-5 ? simd_normalize(away) : -side
        if starts { puddleAt = Self.floor(under: source, away: away, up: up) }
        spill.advance(by: step, source: SIMD3(source.x, source.y, source.z), away: away, up: up)
    }

    /// Where a joint at the end of `chain` is in the skeleton's space, for a pose.
    static func place(_ pose: [JugTransform], along chain: [Int]) -> simd_float4x4 {
        var place = matrix_identity_float4x4
        for joint in chain { place = place * matrix(pose[joint]) }
        return place
    }

    /// A joint's place in its parent's space, as a matrix.
    static func matrix(_ local: JugTransform) -> simd_float4x4 {
        var matrix = simd_float4x4(simd_quatf(ix: local.rotation.x, iy: local.rotation.y, iz: local.rotation.z,
                                              r: local.rotation.w))
        matrix.columns.0 *= local.scale.x
        matrix.columns.1 *= local.scale.y
        matrix.columns.2 *= local.scale.z
        matrix.columns.3 = SIMD4(local.translation, 1)
        return matrix
    }

    /// The turn alone of a place: its three directions, each of length 1.
    static func turn(_ place: simd_float4x4) -> simd_float3x3 {
        func direction(_ column: SIMD4<Float>) -> SIMD3<Float> {
            let direction = SIMD3(column.x, column.y, column.z)
            let length = simd_length(direction)
            return length > 1e-6 ? direction / length : direction
        }
        return simd_float3x3(direction(place.columns.0), direction(place.columns.1), direction(place.columns.2))
    }

    // MARK: Pose

    /// Stands the jug still: idle, the wanted expression fully on, eyes ahead, water at its level
    /// (with reduced motion; the saving presentation lets the level finish its short ease), nothing
    /// in the air.
    private mutating func settle() {
        if let idle = library.clips[Self.idle] { move = Playing(clip: idle, time: 0) }
        following = nil
        leaving = nil
        blend = 1
        gazeTime = 0
        settleFace()
        if reduceMotion { water.settle(at: water.target) } else { water.calm() }
        spill.clear()
        spillIn = nil
        swell = heavy
        puddle = wet
    }

    /// Puts the wanted expression fully on and the eyes where they are asked to look, at once, and
    /// leaves the body as it is: for a pose that is held still.
    mutating func settleFace() {
        changed = true
        expression = wanted
        worn = 1
        blink = nil
        aim = gaze.map(Self.onCircle) ?? .zero
        aimed = gaze == nil ? 0 : 1
    }

    /// Stills the water where the day's level is and takes any flying water away: for a pose that
    /// is held still.
    mutating func settleWater() {
        changed = true
        water.settle(at: water.target)
        spill.clear()
        spillIn = nil
        swell = heavy
        puddle = wet
    }

    private func pose(into pose: inout [JugTransform]) {
        if pose.count == library.rest.count {
            for joint in pose.indices { pose[joint] = library.rest[joint] }
        } else {
            pose = library.rest
        }
        if let leaving {
            library.sample(leaving.clip, at: leaving.time, into: &pose)
            // Ease in and out, so the hand-over has no visible start or stop.
            library.sample(move.clip, at: move.time, into: &pose, weight: blend * blend * (3 - 2 * blend))
        } else {
            library.sample(move.clip, at: move.time, into: &pose)
        }
        if let blink, let clip = library.blinks[expression] {
            library.sample(clip, at: blink, into: &pose)
        } else if let clip = library.faces[expression] {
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
    }
}
