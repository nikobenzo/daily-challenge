import AppKit
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import DailyChallengeProof

// Pictures of the Mac's jug, to look at beside the iPhone's stills. Opt-in:
//
//   DAILY_CHALLENGE_JUG_SNAPSHOT_DIR=/tmp/mac-jug swift test --filter theMacsJugDrawnOffscreenBesideTheIPhonesStills
//
// The Mac's stage is drawn offscreen (no window), standing still, at 0, 2,250, 2,500 and 4,000 ml,
// and held in the two poses the stills `JugCheer` and `JugHello` were taken in, each in the light
// and the dark look. Each picture is finished the way design/brand-art finished the iPhone's stills
// (tools/jug_stills.py): the renderer's Display P3 numbers are brought to sRGB, drawn at twice the
// stills' size and averaged down, and shown on the ground the look is made for, Pearl or Ink, as
// the layer shows them (the picture's numbers plus what is left of the ground). What is written,
// 604 × 780 pixels like the stills in the catalogue:
//
//   mac-jug-<name>-<look>.png   the Mac's stage on its ground (<name>: the millilitres, cheer, hello)
//   compare-<name>-<look>.png   the iPhone's still on the same ground | the Mac's stage | where they differ (× 8)
//   report.txt                  how far apart the two are, and the row the water's surface is in
//
// 2,250 ml is the level Today's stand-in rounds up to `JugFill5`, so the Mac's surface there stands
// lower than the still's by design; 2,500 ml is the still's own level and has to agree.

private let pearl = [0xF8 / 255.0, 0xF9 / 255.0, 0xFC / 255.0]
private let ink = [0x10 / 255.0, 0x1B / 255.0, 0x34 / 255.0]
/// Linear Display P3 to linear sRGB (design/brand-art/tools/jug_stills.py).
private let p3ToSRGB = [[1.2249401, -0.2249404, 0.0], [-0.0420569, 1.0420571, 0.0], [-0.0196376, -0.0786361, 1.0982735]]
/// The stills' canvas in the drawn area at 7.5 pixels a point (1320 × 1470): left, top, width, height.
private let cut = (left: 180, top: 224, width: 960, height: 1_240)
/// The stills in the catalogue: the canvas scaled to the iPhone's 3x.
private let still = (width: 604, height: 780)

private func decode(_ value: Double) -> Double {
    value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
}

private func encode(_ value: Double) -> Double {
    let value = max(value, 0)
    return value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055
}

/// An opaque sRGB picture: red, green, blue in 0...1, row by row.
private struct Plain {
    var width: Int
    var height: Int
    var values: [Double]

    func image() throws -> CGImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for index in 0..<(width * height) {
            for channel in 0..<3 {
                bytes[index * 4 + channel] = UInt8((min(max(values[index * 3 + channel], 0), 1) * 255).rounded())
            }
        }
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        return try #require(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                    bytesPerRow: width * 4, space: space,
                                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                    provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent))
    }

    /// The same picture at another size, as Core Graphics scales it at its best.
    func scaled(width: Int, height: Int) throws -> Plain {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                             space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.interpolationQuality = .high
        context.draw(try image(), in: CGRect(x: 0, y: 0, width: width, height: height))
        return try Plain(context)
    }

    init(width: Int, height: Int, values: [Double]) {
        self.width = width
        self.height = height
        self.values = values
    }

    init(_ context: CGContext) throws {
        width = context.width
        height = context.height
        let bytes = try #require(context.data).bindMemory(to: UInt8.self, capacity: context.bytesPerRow * height)
        values = [Double](repeating: 0, count: width * height * 3)
        for y in 0..<height {
            for x in 0..<width {
                for channel in 0..<3 {
                    values[(y * width + x) * 3 + channel] = Double(bytes[y * context.bytesPerRow + x * 4 + channel]) / 255
                }
            }
        }
    }

    func write(to file: URL) throws {
        let destination = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try image(), nil)
        #expect(CGImageDestinationFinalize(destination), "\(file.path) could not be written")
    }

    /// Water seen through the glass, as against the empty glass, on Pearl and on Ink alike: the
    /// water's body is a far stronger blue than the glass over either ground (blue less red is 150
    /// of 255 and more; the glass comes to 85 on Pearl and 126 on Ink), and its paler surface is
    /// brighter in blue than the dark glass and darker in red than the light one.
    func isWater(_ x: Int, _ y: Int) -> Bool {
        let at = (y * width + x) * 3
        let red = values[at] * 255, blue = values[at + 2] * 255
        return blue - red >= 150 || (blue >= 228 && red <= 125)
    }

    /// The highest row in which most of a band across the glass is water; nil with no water. The
    /// band is right of the eyes, inside the neck, and clear of the handle.
    var surfaceRow: Int? {
        let columns = (width * 44 / 100)..<(width * 62 / 100)
        return (0..<height).first { row in columns.count(where: { isWater($0, row) }) > columns.count / 2 }
    }
}

/// The Mac's offscreen picture as the layer shows it on `ground`, on the stills' canvas.
private func shown(_ shot: MacJugShot, on ground: [Double]) -> Plain {
    // Drawn at twice the stills' 7.5 pixels a point.
    let over = 2
    var lookup = [Double](repeating: 0, count: 256)
    for byte in 0..<256 { lookup[byte] = decode(Double(byte) / 255) }
    var values = [Double](repeating: 0, count: cut.width * cut.height * 3)
    shot.bytes.withUnsafeBufferPointer { bytes in
        for y in 0..<cut.height {
            for x in 0..<cut.width {
                // The texture is blue, green, red, alpha: colour multiplied by alpha, mixed in linear
                // light and then given the sRGB curve, in Display P3.
                var red = 0.0, green = 0.0, blue = 0.0, alpha = 0.0
                for row in 0..<over {
                    for column in 0..<over {
                        let at = (((cut.top + y) * over + row) * shot.width + (cut.left + x) * over + column) * 4
                        blue += lookup[Int(bytes[at])]
                        green += lookup[Int(bytes[at + 1])]
                        red += lookup[Int(bytes[at + 2])]
                        alpha += Double(bytes[at + 3]) / 255
                    }
                }
                let samples = Double(over * over)
                red /= samples; green /= samples; blue /= samples; alpha /= samples
                let at = (y * cut.width + x) * 3
                for channel in 0..<3 {
                    let linear = p3ToSRGB[channel][0] * red + p3ToSRGB[channel][1] * green + p3ToSRGB[channel][2] * blue
                    // What the layer shows: these numbers, plus what the picture leaves of the ground.
                    values[at + channel] = min(max(encode(linear) + (1 - alpha) * ground[channel], 0), 1)
                }
            }
        }
    }
    return Plain(width: cut.width, height: cut.height, values: values)
}

/// One of the iPhone's stills, colour and alpha apart as a PNG keeps them, on `ground`.
@MainActor private func iPhoneStill(_ name: String, dark: Bool, on ground: [Double]) throws -> Plain {
    let picture = try #require(MacJugAssets.picture(name, dark: dark))
    #expect(picture.width == still.width && picture.height == still.height)
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(CGContext(data: nil, width: still.width, height: still.height, bitsPerComponent: 8,
                                         bytesPerRow: still.width * 4, space: space,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(picture, in: CGRect(x: 0, y: 0, width: still.width, height: still.height))
    let bytes = try #require(context.data).bindMemory(to: UInt8.self, capacity: context.bytesPerRow * still.height)
    var values = [Double](repeating: 0, count: still.width * still.height * 3)
    for y in 0..<still.height {
        for x in 0..<still.width {
            let at = y * context.bytesPerRow + x * 4
            let alpha = Double(bytes[at + 3]) / 255
            for channel in 0..<3 {
                values[(y * still.width + x) * 3 + channel] = Double(bytes[at + channel]) / 255 + (1 - alpha) * ground[channel]
            }
        }
    }
    return Plain(width: still.width, height: still.height, values: values)
}

@available(macOS 15, *)
@MainActor @Test func theMacsJugDrawnOffscreenBesideTheIPhonesStills() async throws {
    guard let output = ProcessInfo.processInfo.environment["DAILY_CHALLENGE_JUG_SNAPSHOT_DIR"] else { return }
    let folder = URL(fileURLWithPath: output, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    /// Millilitres of a 4,000 ml goal, the still to hold the picture against, whether the two show
    /// the same water (2,250 ml is rounded up to the still of 2,500), and for a still of the jug in
    /// motion the moment of the move it was taken at (design/brand-art/tools/jug_stills.py).
    struct Shot {
        var name: String
        var millilitres: Int
        var still: String
        var sameWater = true
        var move: JugMove?
        var time: Float = 0
    }
    let shots = [
        Shot(name: "0", millilitres: 0, still: "JugFill0"),
        Shot(name: "2250", millilitres: 2_250, still: "JugFill5", sameWater: false),
        Shot(name: "2500", millilitres: 2_500, still: "JugFill5"),
        Shot(name: "4000", millilitres: 4_000, still: "JugFill8"),
        Shot(name: "cheer", millilitres: 4_000, still: "JugCheer", move: .cheer, time: 0.4),
        Shot(name: "hello", millilitres: 3_500, still: "JugHello", move: .hello, time: 0.5)
    ]
    let moves = try JugClipLibrary(data: Data(contentsOf: try #require(MacJugStage.bundled()).moves))
    var report = ["""
        The Mac's jug, drawn offscreen, against the iPhone's stills. Differences are levels of 255 between
        the two pictures on the same ground, over the jug's own box; rows are of 780 (0.212 points each at
        the iPhone's standard size, 0.257 at the Mac's 170-point slot).

        """]
    for dark in [false, true] {
        let ground = dark ? ink : pearl, look = dark ? "dark" : "light"
        for shot in shots {
            let stage = try await macJugStanding(millilitres: shot.millilitres, dark: dark)
            if let move = shot.move {
                // One moment of a move, its own expression fully on, the eyes ahead, the water still.
                let clip = try #require(moves.clips[move.rawValue])
                var pose = moves.rest
                moves.sample(clip, at: shot.time, into: &pose)
                let face = try #require(moves.faces[clip.face ?? JugDirector.open])
                moves.sample(face, at: moves.duration(of: face), into: &pose)
                if let glance = moves.clips[moves.gazeClip] { moves.sample(glance, at: 0, into: &pose) }
                stage.hold(pose, share: min(1, JugDirector.progress(millilitres: shot.millilitres, goal: 4_000)))
            }
            // The whole drawn area, 176 × 196 points, at twice the stills' 7.5 pixels a point.
            guard let drawn = try await macJugShot(of: stage, width: 2_640, height: 2_940) else {
                Issue.record("This Mac has no Metal device: no picture of the jug can be drawn.")
                return
            }
            let mac = try shown(drawn, on: ground).scaled(width: still.width, height: still.height)
            let phone = try iPhoneStill(shot.still, dark: dark, on: ground)
            try mac.write(to: folder.appendingPathComponent("mac-jug-\(shot.name)-\(look).png"))

            // The jug's own box: where either picture is not the bare ground.
            var low = (x: still.width, y: still.height), high = (x: 0, y: 0)
            for y in 0..<still.height {
                for x in 0..<still.width {
                    let at = (y * still.width + x) * 3
                    let bare = (0..<3).allSatisfy { abs(phone.values[at + $0] - ground[$0]) < 0.02 && abs(mac.values[at + $0] - ground[$0]) < 0.02 }
                    if !bare {
                        low = (min(low.x, x), min(low.y, y))
                        high = (max(high.x, x), max(high.y, y))
                    }
                }
            }
            var differences: [Double] = []
            var sheet = Plain(width: still.width * 3, height: still.height, values: [Double](repeating: 0, count: still.width * 3 * still.height * 3))
            for y in 0..<still.height {
                for x in 0..<still.width {
                    let at = (y * still.width + x) * 3
                    for channel in 0..<3 {
                        let difference = abs(phone.values[at + channel] - mac.values[at + channel])
                        if (low.x...high.x).contains(x), (low.y...high.y).contains(y) { differences.append(difference * 255) }
                        sheet.values[(y * sheet.width + x) * 3 + channel] = phone.values[at + channel]
                        sheet.values[(y * sheet.width + still.width + x) * 3 + channel] = mac.values[at + channel]
                        sheet.values[(y * sheet.width + still.width * 2 + x) * 3 + channel] = min(1, difference * 8)
                    }
                }
            }
            try sheet.write(to: folder.appendingPathComponent("compare-\(shot.name)-\(look).png"))
            differences.sort()
            let mean = differences.reduce(0, +) / Double(max(differences.count, 1))
            let most = differences.isEmpty ? 0 : differences[Int(Double(differences.count - 1) * 0.95)]
            let rows = (phone: phone.surfaceRow, mac: mac.surfaceRow)
            func level(_ row: Int?) -> String { row.map { "the surface is in row \($0)" } ?? "no water is drawn" }
            let what = shot.move.map { "\($0.rawValue) at \(shot.time) s, \(shot.millilitres) ml" } ?? "\(shot.millilitres) ml"
            report.append("""
                \(what), \(look), against \(shot.still)\(dark ? "-dark" : ""): mean difference \
                \(String(format: "%.2f", mean)), 95% of the box within \(String(format: "%.1f", most))\
                \(shot.move == nil ? "; on the Mac \(level(rows.mac)), in the still \(level(rows.phone))" : "")\
                \(shot.sameWater ? "" : " (the still holds 2,500 ml)")
                """)
            // The same water: the same picture, to within what two builds of one renderer differ by.
            if shot.sameWater {
                #expect(mean < 3, "\(what), \(look): the Mac's jug is \(mean) levels from the iPhone's still on average")
                guard shot.move == nil else { continue }
                #expect((rows.mac == nil) == (rows.phone == nil), "\(what), \(look)")
                if let mac = rows.mac, let phone = rows.phone {
                    #expect(abs(mac - phone) <= 2, "\(what), \(look): the surface is in row \(mac), the still's in \(phone)")
                }
            } else {
                // Less water than the still shows: a lower surface.
                let mac = try #require(rows.mac), phone = try #require(rows.phone)
                #expect(mac > phone + 5, "\(what), \(look): the surface is in row \(mac), the still's in \(phone)")
            }
        }
    }
    try report.joined(separator: "\n").appending("\n")
        .write(to: folder.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
}
