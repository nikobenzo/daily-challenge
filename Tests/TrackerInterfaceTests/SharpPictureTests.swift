import AppKit
import SwiftUI
import Testing
@testable import DailyChallengeProof

/// The brand's pictures are drawn from a bitmap shrunk once, properly, to the pixels they
/// cover. Before, the display shrank them itself: the mark, 480 or 720 pixels wide, stood 48
/// wide in Me on a 1x display with stepped edges and broken lines (the owner's screenshot,
/// 31 December 2026).
@MainActor @Suite struct SharpPictureTests {
    // MARK: The shrunk bitmap

    /// The shrunk mark is the average of all the pixels each of its own stands for, which is
    /// what a sharp small picture is; reading only the nearest ones, as a display does, is far
    /// from it. Both are measured against a plain average worked out here.
    @Test func theShrunkMarkAveragesEveryPixelItStandsFor() throws {
        let source = try #require(BrandArt.bitmap("BrandMark"))
        #expect(source.width >= 480, "the mark's own pixels, not a small copy")
        for (wide, high) in [(48, 44), (33, 30), (96, 88)] {
            let made = SharpPicture.image("BrandMark", source, wide: wide, high: high)
            #expect(made.width == wide && made.height == high)
            let average = Self.averaged(source, wide: wide, high: high)
            let shrunk = Self.difference(Self.pixels(made), average)
            let skipped = Self.difference(Self.pixels(Self.drawn(source, wide: wide, high: high, quality: .none)), average)
            #expect(shrunk < 0.006, "\(wide) x \(high): the shrunk mark is \(shrunk) from the average")
            #expect(skipped > shrunk * 3, "\(wide) x \(high): skipping pixels (\(skipped)) should be far worse than averaging (\(shrunk))")
            // None of the mark's ink is worn away: `.high` loses a twentieth of it at 48 wide.
            let kept = Self.ink(Self.pixels(made)) / Self.ink(average)
            #expect(abs(kept - 1) < 0.005, "\(wide) x \(high): the shrunk mark keeps \(kept) of its ink")
        }
    }

    @Test func aPictureKeepsItsShapeAndEachSizeIsMadeOnce() throws {
        // As large as fits, centred.
        #expect(SharpPicture.fit(CGSize(width: 720, height: 658), in: CGSize(width: 48, height: 44))
            == CGRect(x: 0, y: (44 - 658.0 * 48 / 720) / 2, width: 48, height: 658.0 * 48 / 720))
        #expect(SharpPicture.fit(CGSize(width: 100, height: 100), in: CGSize(width: 60, height: 20)) == CGRect(x: 20, y: 0, width: 20, height: 20))
        let source = try #require(BrandArt.bitmap("Badge14"))
        let once = SharpPicture.image("Badge14", source, wide: 68, high: 68)
        #expect(once === SharpPicture.image("Badge14", source, wide: 68, high: 68))
        // A wide room leaves the square badge its shape: clear at the sides, ink in the middle.
        let room = Self.pixels(SharpPicture.image("Badge14", source, wide: 120, high: 60))
        #expect(room[(30 * 120 + 5) * 4 + 3] == 0 && room[(30 * 120 + 60) * 4 + 3] == 255)
        // Its own size, or no size at all, gives the picture back untouched.
        #expect(SharpPicture.image("Badge14", source, wide: source.width, high: source.height) === source)
        #expect(SharpPicture.image("Badge14", source, wide: 0, high: 10) === source)
    }

    // MARK: On the display

    /// Me's mark and the header's, laid out for a 1x and a 2x display at a whole and at a
    /// broken position: what is drawn is the shrunk bitmap pixel for pixel, so the display has
    /// nothing left to shrink or shift.
    @Test func theMarkIsDrawnPixelForPixel() throws {
        let source = try #require(BrandArt.bitmap("BrandMark"))
        for scale in [1, 2] as [CGFloat] {
            for size in [44, 30] as [CGFloat] {
                let points = CGSize(width: (size * 1.09).rounded(), height: size)
                let wide = Int(points.width * scale), high = Int(points.height * scale)
                let made = SharpPicture.image("BrandMark", source, wide: wide, high: high)
                // The bitmap itself at its own size on a whole position: nothing can resample it.
                let plain = try Self.rendered(Image(decorative: made, scale: scale), at: CGPoint(x: 6, y: 6), displayScale: scale)
                let expected = try #require(Self.ink(plain), "the bitmap drew nothing")
                #expect(expected.wide == wide && expected.high == high, "the plain bitmap covers \(expected.wide) x \(expected.high) pixels")
                for origin in [CGPoint(x: 6, y: 6), CGPoint(x: 7.33, y: 5.5)] {
                    let mark = try Self.rendered(AppMark(size: size), at: origin, displayScale: scale)
                    let found = try #require(Self.ink(mark), "the mark drew nothing")
                    let name = "mark of \(Int(size)) pt on a \(Int(scale))x display at \(origin.x)"
                    #expect(found.wide == wide && found.high == high, "\(name) covers \(found.wide) x \(found.high) pixels, not \(wide) x \(high)")
                    guard found.wide == expected.wide, found.high == expected.high else { continue }
                    var worst = 0
                    for y in 0..<high {
                        for x in 0..<wide {
                            for channel in 0..<3 {
                                worst = max(worst, abs(Int(mark.at(found.x + x, found.y + y, channel)) - Int(plain.at(expected.x + x, expected.y + y, channel))))
                            }
                        }
                    }
                    #expect(worst <= 2, "\(name): a pixel is \(worst) levels from the shrunk bitmap's")
                }
            }
        }
    }

    // MARK: Measuring

    /// A picture's pixels as premultiplied sRGB bytes, top row first.
    static func pixels(_ image: CGImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                                    bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return bytes
    }

    static func drawn(_ source: CGImage, wide: Int, high: Int, quality: CGInterpolationQuality) -> CGImage {
        let context = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.interpolationQuality = quality
        context.draw(source, in: SharpPicture.fit(CGSize(width: source.width, height: source.height), in: CGSize(width: wide, height: high)))
        return context.makeImage()!
    }

    /// The plain average: each pixel of the small picture is the mean of twelve by twelve
    /// samples of the source spread evenly over the part of it that pixel stands for.
    static func averaged(_ source: CGImage, wide: Int, high: Int) -> [UInt8] {
        let from = pixels(source)
        let fit = SharpPicture.fit(CGSize(width: source.width, height: source.height), in: CGSize(width: wide, height: high))
        let ratio = CGFloat(source.width) / fit.width, samples = 12
        var out = [UInt8](repeating: 0, count: wide * high * 4)
        for y in 0..<high {
            for x in 0..<wide {
                var sum = [Double](repeating: 0, count: 4)
                for j in 0..<samples {
                    for i in 0..<samples {
                        let sx = Int(((CGFloat(x) + (CGFloat(i) + 0.5) / CGFloat(samples) - fit.minX) * ratio).rounded(.down))
                        let sy = Int(((CGFloat(y) + (CGFloat(j) + 0.5) / CGFloat(samples) - fit.minY) * ratio).rounded(.down))
                        guard sx >= 0, sy >= 0, sx < source.width, sy < source.height else { continue }
                        for channel in 0..<4 { sum[channel] += Double(from[(sy * source.width + sx) * 4 + channel]) }
                    }
                }
                for channel in 0..<4 { out[(y * wide + x) * 4 + channel] = UInt8((sum[channel] / Double(samples * samples)).rounded()) }
            }
        }
        return out
    }

    /// How much of a picture is covered: the sum of its pixels' opacity.
    static func ink(_ bytes: [UInt8]) -> Double {
        stride(from: 3, to: bytes.count, by: 4).reduce(0.0) { $0 + Double(bytes[$1]) }
    }

    /// The mean difference between two pictures' bytes, as a part of the whole range.
    static func difference(_ a: [UInt8], _ b: [UInt8]) -> Double {
        zip(a, b).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(a.count) / 255
    }

    struct Rendered {
        let bitmap: NSBitmapImageRep
        func at(_ x: Int, _ y: Int, _ channel: Int) -> UInt8 { bitmap.bitmapData![y * bitmap.bytesPerRow + x * 4 + channel] }
    }

    /// A view on the ground, laid out and drawn for a display of `displayScale`, one bitmap
    /// pixel to each of that display's.
    static func rendered(_ view: some View, at origin: CGPoint, displayScale: CGFloat) throws -> Rendered {
        let canvas = view
            .padding(.leading, origin.x).padding(.top, origin.y).padding(.trailing, 9).padding(.bottom, 9)
            .background(Theme.ground)
            .environment(\.displayScale, displayScale)
        let host = NSHostingView(rootView: canvas)
        host.appearance = NSAppearance(named: .aqua)
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int((host.bounds.width * displayScale).rounded(.up)),
            pixelsHigh: Int((host.bounds.height * displayScale).rounded(.up)), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = host.bounds.size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        if let output = ProcessInfo.processInfo.environment["DAILY_CHALLENGE_SNAPSHOT_DIR"], view is AppMark {
            let directory = URL(fileURLWithPath: output)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try #require(bitmap.representation(using: .png, properties: [:]))
                .write(to: directory.appendingPathComponent("mark-\(Int(host.bounds.height))pt-\(Int(displayScale))x-\(Int(origin.x * 100)).png"))
        }
        return Rendered(bitmap: bitmap)
    }

    /// The box of everything that is not the ground, in pixels from the top left. The ground
    /// is read at the corner; the outermost pixel is left out, where a host a fraction larger
    /// than its content shows through.
    static func ink(_ picture: Rendered) -> (x: Int, y: Int, wide: Int, high: Int)? {
        let bitmap = picture.bitmap
        var box = (minX: Int.max, maxX: Int.min, minY: Int.max, maxY: Int.min)
        for y in 1..<(bitmap.pixelsHigh - 1) {
            for x in 1..<(bitmap.pixelsWide - 1) where (0..<3).contains(where: { abs(Int(picture.at(x, y, $0)) - Int(picture.at(1, 1, $0))) > 0 }) {
                box = (min(box.minX, x), max(box.maxX, x), min(box.minY, y), max(box.maxY, y))
            }
        }
        guard box.minX <= box.maxX else { return nil }
        return (box.minX, box.minY, box.maxX - box.minX + 1, box.maxY - box.minY + 1)
    }
}
