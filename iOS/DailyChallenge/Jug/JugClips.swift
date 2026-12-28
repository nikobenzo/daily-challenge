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

/// The water inside the jug: which blend shape does what, and how big a wave still fits.
struct JugWaterShapes: Sendable {
    /// The blend shape names in the order the model stores their weights.
    let shapes: [String]
    /// What a full day's water looks like. The moves were drawn for this level, so the water never
    /// reaches the neck when the jug leans.
    let designFill: Float
    /// The level shapes from low to full, and the four wave shapes (slosh, its lean, ripple, its
    /// lean). `JugClipLibrary` checks both lists against `shapes` when it reads the file.
    fileprivate let fillKeys: [String]
    fileprivate let waveKeys: [String]
    fileprivate let sloshAmp: Float
    fileprivate let rippleAmp: Float
    fileprivate let waveMax: Float
    fileprivate let room: [Float]
    fileprivate let head: [Float]
    fileprivate let lean: [Float]

    /// The weights for a level (0 a puddle ... 1 brim-full) and two waves of about -1...1: `slosh`
    /// tilts the surface up at the spout, `ripple` is the lazy S of the brand art. In `shapes` order.
    func weights(fill: Float, slosh: Float = 0, ripple: Float = 0) -> [Float] {
        let level = min(max(fill, 0), 1)
        var named: [String: Float] = [:]
        // The level is cross-faded between the two nearest of the evenly spaced fill shapes.
        let steps = fillKeys.count
        let position = level * Float(steps)
        let step = min(Int(position), steps - 1)
        let part = position - Float(step)
        if step >= 1 { named[fillKeys[step - 1]] = 1 - part }
        named[fillKeys[step]] = part
        // Waves shrink where they would not fit: near the fixed bottom, and under the neck.
        let size = abs(slosh) * sloshAmp + abs(ripple) * rippleAmp
        let gain = size > 0
            ? max(0, min(1, table(room, level) / size, table(head, level) / size, waveMax / size))
            : 1
        let tilt = table(lean, level)
        named[waveKeys[0]] = slosh * gain
        named[waveKeys[1]] = slosh * gain * tilt
        named[waveKeys[2]] = ripple * gain
        named[waveKeys[3]] = ripple * gain * tilt
        return shapes.map { named[$0] ?? 0 }
    }

    private func table(_ values: [Float], _ level: Float) -> Float {
        guard values.count > 1 else { return values.first ?? 0 }
        let position = level * Float(values.count - 1)
        let index = min(Int(position), values.count - 2)
        return values[index] + (values[index + 1] - values[index]) * (position - Float(index))
    }
}

/// Every move of the jug, read from `JugClips.bin` (written by the model's build; see
/// docs/jug-character.md). The values are in the model's own joint space, so they go to the
/// skeleton as they are.
struct JugClipLibrary: Sendable {
    enum Failure: Error, Equatable {
        case notAJugFile
        case unsupportedVersion(Int)
        case damaged(String)
    }

    static let version = 1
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
    let water: JugWaterShapes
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
            let shapes: [String]
            let fillKeys: [String]
            let waveKeys: [String]
            let sloshAmp: Float
            let rippleAmp: Float
            let waveMax: Float
            let table: Int
            let room: Int
            let head: Int
            let lean: Int
            let designFill: Float
        }
        let version: Int
        let fps: Float
        let joints: [String]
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
        let water = header.water
        guard water.table >= 2 else { throw Failure.damaged("the water tables are missing") }
        // `JugWaterShapes.weights` picks shapes by these names without looking again, so a file whose
        // lists do not add up is refused here and the flat jug stays on screen.
        guard !water.fillKeys.isEmpty, water.waveKeys.count == 4 else {
            throw Failure.damaged("the water needs its fill shapes and four wave shapes")
        }
        guard Set(water.fillKeys + water.waveKeys).isSubset(of: water.shapes) else {
            throw Failure.damaged("the water names a shape the model does not have")
        }

        self.fps = header.fps
        self.jointNames = header.joints
        self.rest = (0..<jointCount).map { Self.transform(floats, header.rest + $0 * Self.stride) }
        self.clips = clips
        self.gazeClip = header.gazeClip
        self.blinkTimes = header.blinkTimes
        self.expressions = header.expressions
        self.blinking = Set(header.blinking)
        self.water = JugWaterShapes(
            shapes: water.shapes, designFill: water.designFill, fillKeys: water.fillKeys,
            waveKeys: water.waveKeys, sloshAmp: water.sloshAmp, rippleAmp: water.rippleAmp,
            waveMax: water.waveMax,
            room: Array(try slice(water.room, water.table, "the water tables")),
            head: Array(try slice(water.head, water.table, "the water tables")),
            lean: Array(try slice(water.lean, water.table, "the water tables")))
        self.layers = layers
        self.values = floats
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
