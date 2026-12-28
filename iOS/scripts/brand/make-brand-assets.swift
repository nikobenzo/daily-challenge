// Makes the Soft 3D brand pictures from the approved icon study, on this Mac only (Vision and
// Core Graphics; nothing leaves the machine). See docs/brand.md.
//
//   swiftc -O iOS/scripts/brand/make-brand-assets.swift -o build/make-brand-assets
//   build/make-brand-assets <icon.png> <output folder>
//
// <icon.png> is design/redesign/directions2/soft-3d/icon.png on the design-archive branch.
// Output: icon-light.png, icon-dark.png, icon-tinted.png (1024 px, opaque), the cut-out jug as
// mark.png (trimmed, transparent), mark@1x/2x/3x.png, and check-*.png to judge the edges.
import AppKit
import CoreImage
import Vision

setvbuf(stdout, nil, _IONBF, 0)
let arguments = CommandLine.arguments
guard arguments.count == 3 else { print("usage: make-brand-assets <icon.png> <output folder>"); exit(2) }
let source = URL(fileURLWithPath: arguments[1])
let output = URL(fileURLWithPath: arguments[2], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

struct Bitmap {
    var width: Int, height: Int
    /// Straight (not premultiplied) RGBA, 0...1.
    var pixels: [SIMD4<Float>]

    init(width: Int, height: Int, fill: SIMD4<Float> = .zero) {
        self.width = width; self.height = height
        pixels = Array(repeating: fill, count: width * height)
    }

    init(_ image: CGImage) {
        width = image.width; height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        pixels = (0..<(width * height)).map { index in
            let a = Float(bytes[index * 4 + 3]) / 255
            guard a > 0 else { return .zero }
            return SIMD4(Float(bytes[index * 4]) / 255 / a, Float(bytes[index * 4 + 1]) / 255 / a,
                         Float(bytes[index * 4 + 2]) / 255 / a, a)
        }
    }

    subscript(x: Int, y: Int) -> SIMD4<Float> {
        get { pixels[y * width + x] }
        set { pixels[y * width + x] = newValue }
    }

    func cgImage(opaque: Bool = false) -> CGImage {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for index in 0..<(width * height) {
            let p = pixels[index], a = opaque ? 1 : min(1, max(0, p.w))
            for channel in 0..<3 { bytes[index * 4 + channel] = UInt8((min(1, max(0, p[channel])) * a * 255).rounded()) }
            bytes[index * 4 + 3] = UInt8((a * 255).rounded())
        }
        let info = opaque ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue
        let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: sRGB, bitmapInfo: info)!
        return context.makeImage()!
    }

    /// High-quality resample to an exact pixel size.
    func resized(width newWidth: Int, height newHeight: Int) -> Bitmap {
        let context = CGContext(data: nil, width: newWidth, height: newHeight, bitsPerComponent: 8, bytesPerRow: newWidth * 4,
                                space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.interpolationQuality = .high
        context.draw(cgImage(), in: CGRect(x: 0, y: 0, width: newWidth, height: newHeight))
        return Bitmap(context.makeImage()!)
    }

    func cropped(_ rect: (x: Int, y: Int, width: Int, height: Int)) -> Bitmap {
        var result = Bitmap(width: rect.width, height: rect.height)
        for y in 0..<rect.height { for x in 0..<rect.width { result[x, y] = self[rect.x + x, rect.y + y] } }
        return result
    }

    /// Draws `top` over this bitmap with its top-left corner at (x, y).
    mutating func draw(_ top: Bitmap, x originX: Int, y originY: Int, opacity: Float = 1) {
        for y in 0..<top.height { for x in 0..<top.width {
            let tx = originX + x, ty = originY + y
            guard tx >= 0, ty >= 0, tx < width, ty < height else { continue }
            let s = top[x, y], d = self[tx, ty]
            let sa = s.w * opacity, outA = sa + d.w * (1 - sa)
            guard outA > 0 else { continue }
            var out = (s * sa + d * d.w * (1 - sa)) / outA
            out.w = outA
            self[tx, ty] = out
        } }
    }
}

func write(_ image: CGImage, _ name: String) {
    let destination = CGImageDestinationCreateWithURL(output.appendingPathComponent(name) as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("could not write \(name)") }
    print("wrote \(name) \(image.width)x\(image.height)")
}

func colour(_ hex: Int, alpha: Float = 1) -> SIMD4<Float> {
    SIMD4(Float((hex >> 16) & 0xFF) / 255, Float((hex >> 8) & 0xFF) / 255, Float(hex & 0xFF) / 255, alpha)
}

// MARK: 1. Lift the jug off its studio ground

guard let nsImage = NSImage(contentsOf: source), let studio = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fatalError("cannot read \(source.path)")
}
var picture = Bitmap(studio)
let request = VNGenerateForegroundInstanceMaskRequest()
let handler = VNImageRequestHandler(cgImage: studio)
try handler.perform([request])
guard let observation = request.results?.first else { fatalError("Vision found no subject") }
let maskBuffer = try observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler)
let maskImage = CIContext().createCGImage(CIImage(cvPixelBuffer: maskBuffer), from: CGRect(x: 0, y: 0, width: studio.width, height: studio.height))!
let mask = Bitmap(maskImage)
var alpha = (0..<(picture.width * picture.height)).map { mask.pixels[$0].x * mask.pixels[$0].w }

// The studio ground is an even light grey: take it from the border, where no jug is.
var ground = SIMD4<Float>.zero, groundCount: Float = 0
for y in 0..<picture.height { for x in 0..<picture.width where x < 24 || y < 24 || x >= picture.width - 24 || y >= picture.height - 24 {
    ground += picture[x, y]; groundCount += 1
} }
ground /= groundCount
print(String(format: "studio ground #%02X%02X%02X", Int(ground.x * 255), Int(ground.y * 255), Int(ground.z * 255)))

// Vision's mask runs a pixel or two past the jug, so its rim still holds the light studio
// ground: on Ink that reads as a pale halo. The rim is therefore solved again from colour. A
// pixel well inside the mask is jug, a pixel well outside is ground, and each pixel in the band
// between is a mix of the jug colour nearest to it (F) and the ground nearest to it (B):
// its coverage is where it lies between the two, and it takes the jug colour.
let width = picture.width, height = picture.height
func grown(_ flags: [Bool], by radius: Int, value: Bool) -> [Bool] {
    // `value: true` dilates, `value: false` erodes; a separable square brush is close enough at this size.
    var current = flags
    for _ in 0..<radius {
        var next = current
        for y in 1..<(height - 1) { for x in 1..<(width - 1) where current[y * width + x] != value {
            if current[y * width + x - 1] == value || current[y * width + x + 1] == value
                || current[(y - 1) * width + x] == value || current[(y + 1) * width + x] == value {
                next[y * width + x] = value
            }
        } }
        current = next
    }
    return current
}
let hard = alpha.map { $0 > 0.5 }
let band = 4, reach = 9
let inside = grown(hard, by: band, value: false)
let outside = grown(hard, by: band, value: true).map { !$0 }
var solved = picture
var coverageMap = [Float](repeating: 0, count: width * height)
for y in 0..<height { for x in 0..<width {
    let index = y * width + x
    if inside[index] { coverageMap[index] = 1; continue }
    if outside[index] { continue }
    var jugColour = SIMD4<Float>.zero, jugWeight: Float = 0, back = SIMD4<Float>.zero, backWeight: Float = 0
    for dy in -reach...reach { for dx in -reach...reach {
        let nx = x + dx, ny = y + dy
        guard nx >= 0, ny >= 0, nx < width, ny < height else { continue }
        let neighbour = ny * width + nx, weight = 1 / Float(dx * dx + dy * dy + 1)
        if inside[neighbour] { jugColour += picture.pixels[neighbour] * weight; jugWeight += weight }
        else if outside[neighbour] { back += picture.pixels[neighbour] * weight; backWeight += weight }
    } }
    let p = picture.pixels[index]
    let b = backWeight > 0 ? back / backWeight : ground
    var coverage = alpha[index]
    var f = p
    if jugWeight > 0 {
        f = jugColour / jugWeight
        let span = SIMD3(f.x - b.x, f.y - b.y, f.z - b.z), offset = SIMD3(p.x - b.x, p.y - b.y, p.z - b.z)
        let length = (span * span).sum()
        // Where jug and ground are nearly the same colour (the pale rim of the glass) the mix
        // cannot be told from colour, and a rim of ground would not show: keep Vision's coverage.
        let trust = min(1, max(0, (length - 0.02) / 0.08))
        let fromColour = length > 0 ? min(1, max(0, (offset * span).sum() / length)) : coverage
        coverage = trust * fromColour + (1 - trust) * coverage
    }
    coverageMap[index] = coverage
    guard coverage > 0.01 else { continue }
    // The pixel's own colour with the ground's share taken out keeps the jug's darker edge line;
    // a pixel that is mostly ground has too little of the jug in it and takes the nearest jug colour.
    let lifted = (p - b * (1 - coverage)) / coverage
    let own = SIMD4(min(1, max(0, lifted.x)), min(1, max(0, lifted.y)), min(1, max(0, lifted.z)), 1)
    let share = min(1, max(0, (coverage - 0.35) / 0.4))
    solved.pixels[index] = own * share + SIMD4(f.x, f.y, f.z, 1) * (1 - share)
} }
// Smooth the coverage across the band (the colour estimate is noisy pixel to pixel).
var smooth = coverageMap
for y in 1..<(height - 1) { for x in 1..<(width - 1) where !inside[y * width + x] && !outside[y * width + x] {
    var sum: Float = 0, weights: Float = 0
    for dy in -1...1 { for dx in -1...1 {
        let weight: Float = dx == 0 && dy == 0 ? 4 : (dx == 0 || dy == 0 ? 2 : 1)
        sum += coverageMap[(y + dy) * width + x + dx] * weight; weights += weight
    } }
    smooth[y * width + x] = sum / weights
} }
for index in 0..<(width * height) {
    let a = smooth[index]
    if a > 0.01 { solved.pixels[index].w = a } else { solved.pixels[index] = .zero }
}
picture = solved

// Trim to the jug.
var minX = picture.width, minY = picture.height, maxX = 0, maxY = 0
for y in 0..<picture.height { for x in 0..<picture.width where picture[x, y].w > 0.02 {
    minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
} }
let jug = picture.cropped((minX, minY, maxX - minX + 1, maxY - minY + 1))
print("jug \(jug.width)x\(jug.height) at \(minX),\(minY) in \(picture.width)x\(picture.height)")
write(jug.cgImage(), "mark.png")

// The brand mark at 1x, 2x and 3x: 240 points wide.
for scale in 1...3 {
    let width = 240 * scale, height = Int((Float(jug.height) / Float(jug.width) * Float(width)).rounded())
    write(jug.resized(width: width, height: height).cgImage(), scale == 1 ? "mark@1x.png" : "mark@\(scale)x.png")
}

// MARK: 2. App icon: the approved picture, a Dark one on Ink and a monochrome one for tinting

let iconSize = 1024
/// A soft floor shadow under the boots: an ellipse faded with a Gaussian falloff.
func shadow(width: Int, height: Int, tint: SIMD4<Float>, strength: Float) -> Bitmap {
    var result = Bitmap(width: width, height: height)
    for y in 0..<height { for x in 0..<width {
        let nx = (Float(x) + 0.5) / Float(width) * 2 - 1, ny = (Float(y) + 0.5) / Float(height) * 2 - 1
        let falloff = exp(-(nx * nx + ny * ny) * 3.2)
        result[x, y] = SIMD4(tint.x, tint.y, tint.z, strength * falloff)
    } }
    return result
}

write(Bitmap(studio).resized(width: iconSize, height: iconSize).cgImage(opaque: true), "icon-light.png")

// The jug keeps the place and size it has in the approved icon.
let scale = Float(iconSize) / Float(picture.width)
let placed = jug.resized(width: Int((Float(jug.width) * scale).rounded()), height: Int((Float(jug.height) * scale).rounded()))
let placedX = Int((Float(minX) * scale).rounded()), placedY = Int((Float(minY) * scale).rounded())

var dark = Bitmap(width: iconSize, height: iconSize, fill: colour(0x101B34))
// A little lift behind the jug so the Ink ground is not dead flat, as the studio ground is not.
for y in 0..<iconSize { for x in 0..<iconSize {
    let nx = Float(x) / Float(iconSize) - 0.45, ny = Float(y) / Float(iconSize) - 0.42
    let glow = exp(-(nx * nx + ny * ny) * 5) * 0.10
    dark[x, y] = dark[x, y] + SIMD4(glow * 0.35, glow * 0.5, glow, 0)
} }
dark.draw(shadow(width: 760, height: 120, tint: colour(0x050A18), strength: 0.75), x: 150, y: placedY + placed.height - 78)
dark.draw(placed, x: placedX, y: placedY)
write(dark.cgImage(opaque: true), "icon-dark.png")

// Tinted: iOS colours a greyscale picture itself. Plain luminance would lose the jug's parts,
// because water, handle and boots are all dark and the eyes are as pale as the glass. Red and
// green weigh in equally instead, which sets four clear steps: water and handle darkest, then
// the boots, then the frosted glass, with the eyes white and their pupils near black.
var tinted = Bitmap(width: iconSize, height: iconSize, fill: SIMD4(0, 0, 0, 1))
var grey = placed
for index in 0..<grey.pixels.count {
    let p = grey.pixels[index]
    let mixed = 0.45 * p.x + 0.45 * p.y + 0.10 * p.z
    let level = min(1, max(0, 0.20 + 0.80 * mixed))
    grey.pixels[index] = SIMD4(level, level, level, p.w)
}
tinted.draw(grey, x: placedX, y: placedY)
write(tinted.cgImage(opaque: true), "icon-tinted.png")

// MARK: 3. Pictures to judge the cut-out by: the mark on Pearl and on Ink, at 1x and enlarged

for (name, hex) in [("pearl", 0xF8F9FC), ("ink", 0x101B34)] {
    var sheet = Bitmap(width: jug.width + 160, height: jug.height + 160, fill: colour(hex))
    sheet.draw(jug, x: 80, y: 80)
    write(sheet.cgImage(opaque: true), "check-\(name).png")
    // The spout and drop, the handle's inside edge and a boot, at 3x, where a halo would show.
    for (part, rect) in [("spout", (x: 0, y: 0, width: 300, height: 300)),
                         ("handle", (x: jug.width - 380, y: 60, width: 300, height: 300)),
                         ("boot", (x: 0, y: jug.height - 320, width: 300, height: 300))] {
        let crop = sheet.cropped((rect.x + 40, rect.y + 40, rect.width, rect.height))
        let context = CGContext(data: nil, width: 900, height: 900, bitsPerComponent: 8, bytesPerRow: 3600, space: sRGB,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.interpolationQuality = .none
        context.draw(crop.cgImage(opaque: true), in: CGRect(x: 0, y: 0, width: 900, height: 900))
        write(context.makeImage()!, "check-\(name)-\(part).png")
    }
}
