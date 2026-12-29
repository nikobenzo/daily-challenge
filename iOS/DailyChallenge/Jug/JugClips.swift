import Foundation

/// A joint's place relative to its parent joint.
struct JugTransform: Equatable, Sendable {
    var translation: SIMD3<Float>
    /// A unit quaternion: x, y, z, w.
    var rotation: SIMD4<Float>
    var scale: SIMD3<Float>

    static let identity = JugTransform(translation: .zero, rotation: SIMD4(0, 0, 0, 1), scale: .one)

    /// This transform moved `amount` (0...1) of the way to `other`; rotations go the short way round.
    func mixed(with other: JugTransform, _ amount: Float) -> JugTransform {
        if amount <= 0 { return self }
        if amount >= 1 { return other }
        let facing = (rotation * other.rotation).sum() < 0 ? -other.rotation : other.rotation
        let turned = rotation + (facing - rotation) * amount
        let length = (turned * turned).sum().squareRoot()
        return JugTransform(translation: translation + (other.translation - translation) * amount,
                            rotation: length > 0 ? turned / length : rotation,
                            scale: scale + (other.scale - scale) * amount)
    }
}

/// The three parts of the jug that move independently. Every joint belongs to exactly one, so a move
/// for the body, an expression and a glance can all play at once without fighting over a joint.
enum JugLayer: String, Sendable, CaseIterable, Codable {
    case body, face, gaze
}

/// One move: the joints of its layer, sampled `JugClipLibrary.fps` times a second.
struct JugClip: Equatable, Sendable {
    let name: String
    let layer: JugLayer
    /// The number of samples; the move lasts `frames - 1` sample intervals.
    let frames: Int
    let loops: Bool
    /// The expression the jug wears while this move plays, if it asks for one.
    let face: String?
    fileprivate let offset: Int
}

/// Every move of the jug and the inside of its glass, read from `JugClips.bin` (written by the
/// model's build; see docs/jug-character.md). The values are in the model's own joint space, so
/// they go to the skeleton as they are.
struct JugClipLibrary: Sendable {
    enum Failure: Error, Equatable {
        case notAJugFile
        case unsupportedVersion(Int)
        case damaged(String)
    }

    static let version = 2
    /// Floats in one joint sample: translation xyz, rotation xyzw, scale xyz.
    private static let stride = 10

    let fps: Float
    let jointNames: [String]
    /// The pose with nothing playing, one transform per joint.
    let rest: [JugTransform]
    let clips: [String: JugClip]
    /// The loop the eyes follow when idle, and the moments in it (seconds) where a blink looks natural.
    let gazeClip: String
    let blinkTimes: [Float]
    let expressions: [String]
    /// The expressions with open eyes, which can therefore blink.
    let blinking: Set<String>
    /// The inside of the glass, which the water is cut from (`JugWater.swift`).
    let water: JugVessel
    /// For each joint the joint it hangs from, or -1 for a root. A parent always comes first.
    let parents: [Int]
    /// The clips that put an expression on (`Face_<name>`) and blink it (`Blink_<name>`), by the
    /// expression's name, so the director never builds a clip's name while it runs.
    let faces: [String: JugClip]
    let blinks: [String: JugClip]
    private let layers: [JugLayer: [Int]]
    private let values: [Float]

    private struct Header: Decodable {
        struct Clip: Decodable {
            let name: String
            let layer: JugLayer
            let frames: Int
            let loop: Bool
            let face: String?
            let offset: Int
        }
        struct Water: Decodable {
            let joint: String
            let up: [Float]
            let rows: Int
            let columns: Int
            let points: Int
            let normals: Int
            let levels: Int
            let levelCount: Int
            let brim: Float
            let floor: Float
            let spout: [Float]
            let spoutColumn: Int
            let lowColumn: Int
        }
        let version: Int
        let fps: Float
        let joints: [String]
        let parents: [Int]
        let rest: Int
        let layers: [String: [Int]]
        let clips: [Clip]
        let gazeClip: String
        let blinkTimes: [Float]
        let expressions: [String]
        let blinking: [String]
        let water: Water
    }

    init(data: Data) throws {
        let bytes = [UInt8](data)
        guard bytes.count >= 12, Array(bytes[0..<4]) == Array("JUGC".utf8) else { throw Failure.notAJugFile }
        func word(_ at: Int) -> Int {
            Int(bytes[at]) | Int(bytes[at + 1]) << 8 | Int(bytes[at + 2]) << 16 | Int(bytes[at + 3]) << 24
        }
        guard word(4) == Self.version else { throw Failure.unsupportedVersion(word(4)) }
        let headerEnd = 12 + word(8)
        guard headerEnd <= bytes.count, (bytes.count - headerEnd) % 4 == 0 else {
            throw Failure.damaged("the header runs past the end of the file")
        }
        let header: Header
        do {
            header = try JSONDecoder().decode(Header.self, from: Data(bytes[12..<headerEnd]))
        } catch {
            throw Failure.damaged("the header cannot be read")
        }
        var floats = [Float](repeating: 0, count: (bytes.count - headerEnd) / 4)
        for index in floats.indices {
            let at = headerEnd + index * 4
            floats[index] = Float(bitPattern: UInt32(bytes[at]) | UInt32(bytes[at + 1]) << 8
                | UInt32(bytes[at + 2]) << 16 | UInt32(bytes[at + 3]) << 24)
        }
        func slice(_ offset: Int, _ count: Int, _ what: String) throws -> ArraySlice<Float> {
            guard offset >= 0, count >= 0, offset + count <= floats.count else {
                throw Failure.damaged("\(what) lies outside the file")
            }
            return floats[offset..<(offset + count)]
        }

        let jointCount = header.joints.count
        var layers: [JugLayer: [Int]] = [:]
        var owner = [JugLayer?](repeating: nil, count: jointCount)
        for (name, joints) in header.layers {
            guard let layer = JugLayer(rawValue: name) else { throw Failure.damaged("unknown layer \(name)") }
            for joint in joints {
                guard joint >= 0, joint < jointCount, owner[joint] == nil else {
                    throw Failure.damaged("layer \(name) names a joint twice or out of range")
                }
                owner[joint] = layer
            }
            layers[layer] = joints
        }
        guard !owner.contains(nil), header.fps > 0 else {
            throw Failure.damaged("some joint belongs to no layer")
        }

        _ = try slice(header.rest, jointCount * Self.stride, "the rest pose")
        var clips: [String: JugClip] = [:]
        for clip in header.clips {
            let width = (layers[clip.layer]?.count ?? 0) * Self.stride
            guard clip.frames >= 1 else { throw Failure.damaged("\(clip.name) has no samples") }
            _ = try slice(clip.offset, clip.frames * width, clip.name)
            clips[clip.name] = JugClip(name: clip.name, layer: clip.layer, frames: clip.frames,
                                       loops: clip.loop, face: clip.face, offset: clip.offset)
        }
        guard header.parents.count == jointCount,
              header.parents.enumerated().allSatisfy({ $1 >= -1 && $1 < $0 }) else {
            throw Failure.damaged("the joints' parents do not add up")
        }
        // `JugWaterMesh` and the director use the vessel without looking again, so a file whose water
        // does not add up is refused here and the still picture stays on screen.
        let water = try Self.vessel(header.water, joints: header.joints, parents: header.parents, slice: slice)

        self.fps = header.fps
        self.jointNames = header.joints
        self.rest = (0..<jointCount).map { Self.transform(floats, header.rest + $0 * Self.stride) }
        self.clips = clips
        self.gazeClip = header.gazeClip
        self.blinkTimes = header.blinkTimes
        self.expressions = header.expressions
        self.blinking = Set(header.blinking)
        self.water = water
        self.parents = header.parents
        var faces: [String: JugClip] = [:], blinks: [String: JugClip] = [:]
        for name in header.expressions {
            faces[name] = clips["Face_\(name)"]
            blinks[name] = clips["Blink_\(name)"]
        }
        self.faces = faces
        self.blinks = blinks
        self.layers = layers
        self.values = floats
    }

    /// Reads the inside of the glass and checks every promise the app's water relies on.
    private static func vessel(_ water: Header.Water, joints: [String], parents: [Int],
                               slice: (Int, Int, String) throws -> ArraySlice<Float>) throws -> JugVessel {
        guard water.rows >= 4, water.columns >= 8, water.levelCount >= 2 else {
            throw Failure.damaged("the water's vessel has no grid or no levels")
        }
        guard water.spout.count == 3, water.up.count == 3,
              (0..<water.columns).contains(water.spoutColumn), (0..<water.columns).contains(water.lowColumn) else {
            throw Failure.damaged("the water's vessel names a place it does not have")
        }
        guard var joint = joints.firstIndex(of: water.joint) else {
            throw Failure.damaged("the water's vessel turns with a joint the moves do not have")
        }
        var chain = [joint]
        while parents[joint] >= 0 {
            joint = parents[joint]
            chain.append(joint)
        }
        let count = water.rows * water.columns
        func vectors(_ offset: Int, _ what: String) throws -> [SIMD3<Float>] {
            let values = try slice(offset, count * 3, what)
            return (0..<count).map { SIMD3(values[values.startIndex + $0 * 3], values[values.startIndex + $0 * 3 + 1],
                                           values[values.startIndex + $0 * 3 + 2]) }
        }
        let points = try vectors(water.points, "the water's vessel")
        let normals = try vectors(water.normals, "the water's vessel")
        let levels = Array(try slice(water.levels, water.levelCount, "the water's levels"))
        guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }),
              normals.allSatisfy({ abs(($0 * $0).sum() - 1) < 0.02 }) else {
            throw Failure.damaged("the water's vessel is not a surface")
        }
        // Standing upright, every column must cross a level surface once: it rises from row to row.
        for column in 0..<water.columns {
            for row in 2..<water.rows where points[row * water.columns + column].y <= points[(row - 1) * water.columns + column].y {
                throw Failure.damaged("a column of the water's vessel does not rise")
            }
        }
        guard zip(levels, levels.dropFirst()).allSatisfy({ $0 < $1 }),
              abs(levels[0] - water.floor) < 1e-5, abs(levels[levels.count - 1] - water.brim) < 1e-5 else {
            throw Failure.damaged("the water's levels do not rise from the floor to the brim")
        }
        let rim = points[((water.rows - 1) * water.columns)...].map(\.y).min() ?? 0
        guard water.floor < water.brim, water.brim <= rim, water.floor >= points[0].y - 1e-3 else {
            throw Failure.damaged("the water's brim is not inside the glass")
        }
        let up = SIMD3(water.up[0], water.up[1], water.up[2])
        guard abs((up * up).sum() - 1) < 1e-3 else { throw Failure.damaged("the water's up is not a direction") }
        return JugVessel(chain: chain.reversed(), rows: water.rows, columns: water.columns, points: points,
                         normals: normals, levels: levels, floor: water.floor, brim: water.brim,
                         spout: SIMD3(water.spout[0], water.spout[1], water.spout[2]),
                         spoutColumn: water.spoutColumn, lowColumn: water.lowColumn, up: up)
    }

    /// The joints a layer owns, as indices into `jointNames`.
    func joints(of layer: JugLayer) -> [Int] { layers[layer] ?? [] }

    /// How long a move lasts, in seconds.
    func duration(of clip: JugClip) -> Float { Float(clip.frames - 1) / fps }

    /// Puts the move's joints at `time` into `pose`, leaving the joints of other layers alone.
    /// `weight` below 1 blends toward the move from what `pose` already holds. A looping move wraps;
    /// any other holds its first or last sample outside its length.
    func sample(_ clip: JugClip, at time: Float, into pose: inout [JugTransform], weight: Float = 1) {
        let joints = joints(of: clip.layer)
        guard weight > 0, pose.count == jointNames.count, !joints.isEmpty else { return }
        let last = clip.frames - 1
        var position = time * fps
        if last == 0 {
            position = 0
        } else if clip.loops {
            position = position.truncatingRemainder(dividingBy: Float(last))
            if position < 0 { position += Float(last) }
        } else {
            position = min(max(position, 0), Float(last))
        }
        let first = min(Int(position), max(last - 1, 0))
        let part = position - Float(first)
        let width = joints.count * Self.stride
        for (column, joint) in joints.enumerated() {
            let at = clip.offset + first * width + column * Self.stride
            var sampled = Self.transform(values, at)
            if part > 0, first < last {
                sampled = sampled.mixed(with: Self.transform(values, at + width), part)
            }
            pose[joint] = pose[joint].mixed(with: sampled, weight)
        }
    }

    private static func transform(_ values: [Float], _ at: Int) -> JugTransform {
        JugTransform(translation: SIMD3(values[at], values[at + 1], values[at + 2]),
                     rotation: SIMD4(values[at + 3], values[at + 4], values[at + 5], values[at + 6]),
                     scale: SIMD3(values[at + 7], values[at + 8], values[at + 9]))
    }
}
