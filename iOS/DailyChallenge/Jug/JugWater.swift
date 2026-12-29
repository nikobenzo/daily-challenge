import Foundation
import simd

// The jug's water. Nothing here draws: `JugVessel` is the inside of the glass, `JugWaterMotion` says
// how full the jug is and how its surface lies from moment to moment, and `JugSpill` is the water
// that runs over. `JugDirector` drives all three and `JugWaterMesh` draws the result.

/// The inside of the glass: the surface the water lies against, and how high the water stands for a
/// share of what the jug holds. Read from `JugClips.bin`, where the model's build wrote it from the
/// glass's own shape (design/jug-3d `jug/vessel.py`).
///
/// Vessel space is the glass's own: its origin is the middle of the belly, x points to the handle,
/// y up and z to the viewer while the jug stands at rest. The glass turns; this space turns with it.
struct JugVessel: Sendable, Equatable {
    /// The joints from the skeleton's root down to the one the glass turns with
    /// (`JugClipLibrary.jointNames` indices).
    let chain: [Int]
    let rows: Int
    let columns: Int
    /// `rows * columns` points, row by row from the pole of the belly (row 0) up to the rim. A
    /// column runs up the glass; column `spoutColumn` ends at the tip of the lip.
    let points: [SIMD3<Float>]
    /// The surface's outward direction at each point.
    let normals: [SIMD3<Float>]
    /// The height of the surface, above the middle of the belly, for shares of the jug's volume
    /// spaced evenly from none (`floor`) to full (`brim`).
    let levels: [Float]
    /// The inside of the glass's bottom.
    let floor: Float
    /// Where the surface of a full jug stands: just under the lowest point of the rim.
    let brim: Float
    /// The tip of the lip, where water leaves.
    let spout: SIMD3<Float>
    let spoutColumn: Int
    /// The column whose top is the lowest point of the rim (the handle's side).
    let lowColumn: Int
    /// "Up" in the skeleton's space, which the joints' values are in.
    let up: SIMD3<Float>
    /// How far under the rim's lowest point a full jug's surface stands.
    let clearance: Float

    init(chain: [Int], rows: Int, columns: Int, points: [SIMD3<Float>], normals: [SIMD3<Float>], levels: [Float],
         floor: Float, brim: Float, spout: SIMD3<Float>, spoutColumn: Int, lowColumn: Int, up: SIMD3<Float>) {
        self.chain = chain
        self.rows = rows
        self.columns = columns
        self.points = points
        self.normals = normals
        self.levels = levels
        self.floor = floor
        self.brim = brim
        self.spout = spout
        self.spoutColumn = spoutColumn
        self.lowColumn = lowColumn
        self.up = up
        clearance = (points[((rows - 1) * columns)...].map(\.y).min() ?? brim) - brim
    }

    func point(row: Int, column: Int) -> SIMD3<Float> { points[row * columns + column] }

    /// The height of the surface when the jug holds `share` (0...1) of what it holds to the brim:
    /// where that much water really stands in a glass of this shape.
    func height(share: Float) -> Float {
        let position = min(max(share, 0), 1) * Float(levels.count - 1)
        let index = min(Int(position), levels.count - 2)
        return levels[index] + (levels[index + 1] - levels[index]) * (position - Float(index))
    }

    /// The share of the jug's volume below a surface at `height`: the reverse of `height(share:)`.
    func share(height: Float) -> Float {
        guard height > levels[0] else { return 0 }
        guard let above = levels.firstIndex(where: { $0 >= height }) else { return 1 }
        let part = (height - levels[above - 1]) / (levels[above] - levels[above - 1])
        return (Float(above - 1) + part) / Float(levels.count - 1)
    }

    /// How high a flat surface facing `normal` (vessel space) can stand before water runs over the
    /// rim: the height of the rim's lowest point, measured along that normal.
    func rimHeight(along normal: SIMD3<Float>) -> Float {
        var lowest = Float.infinity
        let top = (rows - 1) * columns
        for column in 0..<columns { lowest = min(lowest, simd_dot(normal, points[top + column])) }
        return lowest
    }
}

/// Where the water's surface is: a flat plane in vessel space, `normal · point = height`.
struct JugWaterSurface: Equatable, Sendable {
    var normal = SIMD3<Float>(0, 1, 0)
    var height: Float = 0
    /// No water at all: nothing is drawn.
    var isEmpty = true
}

/// How full the jug is and how its water moves. The level follows the day's water; the surface is
/// a flat plane that stays level with the ground whatever the glass does, leans and swings back
/// when the jug moves or a glass arrives (a damped spring, not a fluid), and for a moment runs up
/// the lip when the jug overflows.
struct JugWaterMotion: Sendable, Equatable {
    // MARK: Tuning

    /// Seconds for the level to cover about two thirds of a change.
    static let rise: Float = 0.30
    /// The same in the saving presentation (Low Power Mode, a hot phone): a short ease, no slosh.
    static let savingRise: Float = 0.05
    /// The slosh: swings a second, and the share of critical damping (lower rings longer).
    static let sloshFrequency: Float = 1.75
    static let sloshDamping: Float = 0.2
    /// How much a change of the jug's speed (metres a second) throws the surface (radians a second).
    static let carry: Float = 26
    /// How much a turn of the glass (the change of its axis) drags the surface with it.
    static let swing: Float = 2.6
    /// The surface leans no further than this, in radians.
    static let steepest: Float = 0.24
    /// The level's own bob: swings a second, damping, how much a change of the jug's vertical speed
    /// (metres a second) presses it down (the same again, of the level), and how far it goes at most
    /// (metres).
    static let bobFrequency: Float = 2.6
    static let bobDamping: Float = 0.3
    static let weight: Float = 0.2
    static let deepestBob: Float = 0.004
    /// A glass arriving throws the surface by up to this much (radians a second).
    static let pourKick: Float = 1.5
    /// Overflowing: the surface runs up the lip by this lean (radians) while the jug is held full to
    /// the rim, rising over `surgeIn` seconds, staying `surgeHold` and falling back over `surgeOut`.
    static let surgeLean: Float = 0.215
    static let surgeIn: Float = 0.16, surgeHold: Float = 0.26, surgeOut: Float = 0.3
    /// Below these the surface counts as still: more than the idle loop's sway stirs up (a fifth of
    /// a degree), so a jug that only breathes has calm water and asks for the slow clock.
    private static let quietLean: Float = 0.004, quietSpeed: Float = 0.03
    private static let quietBob: Float = 0.00006, quietBobSpeed: Float = 0.0012

    /// The share of the jug's volume that shows, 0...1.
    private(set) var share: Float
    private(set) var target: Float
    /// The lean of the surface, in radians: x raises it at the spout, y on the viewer's side.
    private(set) var lean = SIMD2<Float>.zero
    private var leanSpeed = SIMD2<Float>.zero
    private(set) var bob: Float = 0
    private var bobSpeed: Float = 0
    /// Seconds into an overflow's surge.
    private var surge: Float?
    private var lastOrigin: SIMD3<Float>?
    private var lastVelocity: SIMD3<Float>?
    private var lastAxis: SIMD3<Float>?
    private var pours = 0

    init(share: Float) {
        let share = min(max(share, 0), 1)
        self.share = share
        target = share
    }

    /// The level is on its way, the surface is swinging or water is running up the lip.
    var isMoving: Bool {
        share != target || surge != nil || bob != 0 || bobSpeed != 0 || lean != .zero || leanSpeed != .zero
    }

    /// Puts the level where it belongs at once, with a still surface.
    mutating func settle(at share: Float) {
        target = min(max(share, 0), 1)
        self.share = target
        calm()
    }

    /// Stills the surface where the level is, and forgets how the jug was moving.
    mutating func calm() {
        lean = .zero
        leanSpeed = .zero
        bob = 0
        bobSpeed = 0
        surge = nil
        lastOrigin = nil
        lastVelocity = nil
        lastAxis = nil
    }

    /// Sends the level toward `share`. `stirred`: the water arrives (or leaves) and the surface is
    /// thrown by it; otherwise the level glides.
    mutating func pour(to share: Float, stirred: Bool) {
        let wanted = min(max(share, 0), 1)
        guard wanted != target else { return }
        if stirred {
            // Each glass lands a little differently: the direction steps round by the golden angle.
            pours += 1
            let angle = Float(pours) * 2.399963
            let size = Self.pourKick * min(1, max(0.4, abs(wanted - target) * 7)) * (wanted > target ? 1 : 0.55)
            leanSpeed += SIMD2(cos(angle), 0.6 * sin(angle)) * size
        }
        target = wanted
    }

    /// The jug overflows: for a moment the water stands to the rim and runs up the lip.
    mutating func overflow() { surge = 0 }

    /// How far the overflow's surge is in, 0 (not at all) ... 1.
    var surging: Float {
        guard let age = surge else { return 0 }
        if age < Self.surgeIn { return Self.smooth(age / Self.surgeIn) }
        let falling = age - Self.surgeIn - Self.surgeHold
        return falling <= 0 ? 1 : 1 - Self.smooth(falling / Self.surgeOut)
    }

    /// Lets `step` seconds pass. `origin` is the middle of the belly and `axis` the glass's own up,
    /// both in the skeleton's space; `side` (toward the handle) and `up` give that space's level
    /// directions. `saving`: only the level moves, over a short ease.
    mutating func advance(by step: Float, origin: SIMD3<Float>, axis: SIMD3<Float>, side: SIMD3<Float>,
                          up: SIMD3<Float>, saving: Bool) {
        guard step > 0 else { return }
        let time = saving ? Self.savingRise : Self.rise
        share += (target - share) * (1 - exp(-step / time))
        if abs(target - share) < 0.0004 { share = target }
        guard !saving else {
            calm()
            return
        }
        let back = simd_cross(up, side)
        // The jug's own movement throws the water: a change of speed tips the surface against it,
        // presses it down or lets it rise, and a turning glass drags it along.
        if let last = lastOrigin {
            let velocity = (origin - last) / step
            // The first speed seen is where the jug already was going, not a change of it.
            if let before = lastVelocity {
                let change = velocity - before
                leanSpeed += Self.carry * SIMD2(simd_dot(change, side), simd_dot(change, back))
                bobSpeed -= Self.weight * simd_dot(change, up)
            }
            lastVelocity = velocity
        }
        lastOrigin = origin
        if let last = lastAxis {
            let turn = axis - last
            leanSpeed += Self.swing * SIMD2(simd_dot(turn, side), simd_dot(turn, back))
        }
        lastAxis = axis

        // Two damped springs, stepped finely enough to stay true at a slow frame rate.
        let count = max(1, Int((step * 120).rounded(.up)))
        let part = step / Float(count)
        let omega = 2 * Float.pi * Self.sloshFrequency
        for _ in 0..<count {
            leanSpeed += (-omega * omega * lean - 2 * Self.sloshDamping * omega * leanSpeed) * part
            lean += leanSpeed * part
            bobSpeed += (-Self.bobOmega * Self.bobOmega * bob - 2 * Self.bobDamping * Self.bobOmega * bobSpeed) * part
            bob += bobSpeed * part
        }
        let size = simd_length(lean)
        if size > Self.steepest {
            lean *= Self.steepest / size
            leanSpeed *= 0.5
        }
        bob = min(max(bob, -Self.deepestBob), Self.deepestBob)
        if simd_length(lean) < Self.quietLean, simd_length(leanSpeed) < Self.quietSpeed {
            lean = .zero
            leanSpeed = .zero
        }
        if abs(bob) < Self.quietBob, abs(bobSpeed) < Self.quietBobSpeed {
            bob = 0
            bobSpeed = 0
        }
        if let age = surge {
            let next = age + step
            if next < Self.surgeIn + Self.surgeHold + Self.surgeOut {
                surge = next
            } else {
                // The water that ran up the lip falls back into the jug and swings on.
                surge = nil
                leanSpeed.x -= 0.5
            }
        }
    }

    /// The surface for a glass turned by `turn` (vessel space to the skeleton's), in vessel space.
    func surface(in vessel: JugVessel, turn: simd_float3x3, side: SIMD3<Float>) -> JugWaterSurface {
        guard share > 0 || target > 0 else { return JugWaterSurface() }
        let up = vessel.up
        let surging = self.surging
        let leaning = lean + SIMD2(Self.surgeLean * surging, 0)
        // Raised at the spout, the surface faces the handle a little.
        let facing = simd_normalize(up + tan(leaning.x) * side + tan(leaning.y) * simd_cross(up, side))
        let normal = simd_normalize(turn.transpose * facing)
        // The plane turns about the point of the jug's upright axis where the level stands, so a lean
        // moves no water in or out; an overflow lifts it to wherever the rim lets it stand.
        let wanted = vessel.height(share: share) + bob + surging * 0.05
        let limit = vessel.rimHeight(along: normal) - vessel.clearance
        let height = min(wanted * max(normal.y, 0.2), limit)
        return JugWaterSurface(normal: normal, height: max(height, vessel.floor + 0.0002), isEmpty: false)
    }

    private static let bobOmega = 2 * Float.pi * bobFrequency

    private static func smooth(_ x: Float) -> Float {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// One piece of the water that runs over: a drop in the air, then a splash on the floor.
struct JugSpillPiece: Equatable, Sendable {
    /// In the skeleton's space. The piece does not follow the jug once it has left the lip.
    var position = SIMD3<Float>.zero
    var velocity = SIMD3<Float>.zero
    /// Metres; 0 while the piece is not drawn.
    var radius: Float = 0
    /// 0 a drop ... 1 lying flat on the floor.
    var flat: Float = 0
    var opacity: Float = 0
    /// Seconds since it left the lip (below 0: waiting to be used) and since it landed (below 0: in the air).
    fileprivate var age: Float = -1
    fileprivate var landed: Float = -1
    fileprivate var size: Float = 0
}

/// The water that runs over the lip: the drop that hangs there lets go a short stream that breaks
/// into drops, falls to the floor and is gone. A fixed set of pieces is used again for every
/// overflow, each for a bounded time; there is no physics engine and nothing is made while it runs.
struct JugSpill: Sendable, Equatable {
    // MARK: Tuning

    /// How many pieces there are, ever.
    static let pieces = 8
    /// No piece lives longer than this many seconds, so no overflow shows for more than `longest`.
    static let life: Float = 1.1
    static var longest: Float { releases[pieces - 1] + life }
    /// When each piece of a full overflow leaves the lip (seconds), and how big it is (metres): a
    /// few large ones close together read as a stream, the later ones as drops.
    static let releases: [Float] = [0, 0.05, 0.1, 0.155, 0.22, 0.3, 0.39, 0.5]
    static let sizes: [Float] = [0.0054, 0.005, 0.0046, 0.0042, 0.0037, 0.0033, 0.003, 0.0027]
    /// Away from the jug, up, and to the side as a piece leaves (metres a second), piece by piece.
    /// Water running over has almost no speed of its own: it falls.
    static let outward: [Float] = [0.05, 0.035, 0.06, 0.03, 0.07, 0.04, 0.055, 0.025]
    static let upward: [Float] = [0.02, -0.03, 0.04, -0.05, 0.03, -0.02, 0.05, -0.04]
    static let sideways: [Float] = [0.008, -0.012, 0.016, -0.005, -0.018, 0.011, 0.003, -0.01]
    /// A toy's gravity (metres a second squared): the jug is 19 cm tall, and at the real 9.8 its
    /// water would reach the floor in a sixth of a second, too quick to see fall.
    static let gravity: Float = 4.2
    /// Seconds a splash takes to spread and fade on the floor.
    static let splash: Float = 0.32

    private(set) var drops = [JugSpillPiece](repeating: JugSpillPiece(), count: pieces)
    /// Pieces of the overflow in hand still to leave, the place of the next one in the tables, and
    /// the seconds since that overflow began.
    private var waiting = 0
    private var next = 0
    private var clock: Float = 0

    /// Water is in the air or about to be.
    var isActive: Bool { waiting > 0 || drops.contains { $0.age >= 0 } }

    /// Starts an overflow of `size` (0 a splash of a few drops ... 1 a whole glass over).
    mutating func start(size: Float) {
        waiting = min(Self.pieces, 3 + Int((min(max(size, 0), 1) * Float(Self.pieces - 3)).rounded()))
        next = 0
        clock = 0
    }

    /// Takes every piece away at once.
    mutating func clear() {
        waiting = 0
        for index in drops.indices { drops[index] = JugSpillPiece() }
    }

    /// Lets `step` seconds pass. `source` is where the water lets go (the drop at the lip) and
    /// `away` the level direction from the jug out over it, in the skeleton's space, where the floor
    /// is `up · point = 0`.
    mutating func advance(by step: Float, source: SIMD3<Float>, away: SIMD3<Float>, up: SIMD3<Float>) {
        guard step > 0, isActive else { return }
        let side = simd_cross(up, away)
        for index in drops.indices where drops[index].age >= 0 {
            var drop = drops[index]
            drop.age += step
            if drop.landed < 0 {
                drop.velocity -= up * (Self.gravity * step)
                drop.position += drop.velocity * step
                drop.radius = drop.size * min(1, 0.35 + drop.age / 0.08)
                if simd_dot(drop.position, up) <= drop.size * 0.4 {
                    drop.position -= up * (simd_dot(drop.position, up) - drop.size * 0.25)
                    drop.velocity = .zero
                    drop.landed = 0
                }
            } else {
                drop.landed += step
                let spread = min(1, drop.landed / Self.splash)
                drop.flat = min(1, drop.landed / 0.07)
                drop.opacity = 1 - spread * spread
                drop.radius = drop.size * (1 + 0.9 * spread)
            }
            if drop.age >= Self.life || drop.landed >= Self.splash { drop = JugSpillPiece() }
            drops[index] = drop
        }
        clock += step
        while waiting > 0, clock >= Self.releases[next] {
            // The piece of this place in the stream, if it is free; a busy one is skipped, never waited for.
            if drops[next].age < 0 {
                var drop = JugSpillPiece()
                drop.size = Self.sizes[next]
                drop.radius = drop.size * 0.35
                drop.opacity = 1
                drop.position = source
                drop.velocity = away * Self.outward[next] + up * Self.upward[next] + side * Self.sideways[next]
                drop.age = 0
                drops[next] = drop
            }
            next += 1
            waiting -= 1
        }
    }
}
