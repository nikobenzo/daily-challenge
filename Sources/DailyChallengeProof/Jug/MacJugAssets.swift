import CoreGraphics
import Foundation
import ImageIO

/// Where the jug's files are: the model, its moves and the still pictures.
///
/// The built app carries them in `Contents/Resources/Jug/`; `scripts/build-proof.sh` copies them
/// there from the iPhone's folders, which stay the only place they are kept. `swift test` and
/// `swift run` have no app around them and read the same files from the checkout, in Debug builds
/// only: a release binary holds no path of the Mac it was built on.
enum MacJugAssets {
    /// The folder inside the app's resources.
    static let folder = "Jug"
    static let model = (name: "Jug", extension: "usdz")
    static let moves = (name: "JugClips", extension: "bin")
    /// The stills of the standing jug, by eighths of the day's goal, and the other poses. Each has a
    /// light and a dark file (`pictureFile`). `scripts/build-proof.sh` copies the same names.
    static let fills = (0...8).map { "JugFill\($0)" }
    static let poses = ["JugCheer", "JugHappy", "JugHello", "JugJump", "JugSleep"]

    /// A file of the jug's, or nil when it is nowhere to be found.
    static func url(_ name: String, extension ext: String) -> URL? {
        url(name, extension: ext, resources: Bundle.main.resourceURL)
    }

    /// The same, for an app whose resources are at `resources` (the tests point it at a built app).
    static func url(_ name: String, extension ext: String, resources: URL?) -> URL? {
        let file = "\(name).\(ext)"
        if let bundled = resources?.appendingPathComponent(folder, isDirectory: true).appendingPathComponent(file),
           FileManager.default.fileExists(atPath: bundled.path) {
            return bundled
        }
        #if DEBUG
        return checkout(file)
        #else
        return nil
        #endif
    }

    /// The file name (without `.png`) of a still for one look: `JugFill3@3x`, `JugFill3-dark@3x`.
    /// They are the iPhone's 3x pictures, 604 × 780 pixels, and the names the asset catalogue gives them.
    static func pictureFile(_ name: String, dark: Bool) -> String {
        "\(name)\(dark ? "-dark" : "")@3x"
    }

    /// A still picture for the light or the dark look. A missing dark file gives the light one; nil
    /// when neither is there. Read once and kept.
    @MainActor static func picture(_ name: String, dark: Bool) -> CGImage? {
        let file = pictureFile(name, dark: dark)
        if let known = pictures[file] { return known ?? (dark ? picture(name, dark: false) : nil) }
        let read = url(file, extension: "png").flatMap { url -> CGImage? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        pictures[file] = .some(read)
        return read ?? (dark ? picture(name, dark: false) : nil)
    }

    @MainActor private static var pictures: [String: CGImage?] = [:]

    #if DEBUG
    /// The same file in the checkout this was built from. `Jug.usdz` and `JugClips.bin` lie beside
    /// the iPhone's jug sources; `JugFill3-dark@3x.png` lies in the catalogue's `JugFill3.imageset`.
    private static func checkout(_ file: String, source: String = #filePath) -> URL? {
        // …/Sources/DailyChallengeProof/Jug/MacJugAssets.swift
        var root = URL(fileURLWithPath: source)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let beside = root.appendingPathComponent("iOS/DailyChallenge/Jug").appendingPathComponent(file)
        if FileManager.default.fileExists(atPath: beside.path) { return beside }
        let set = file.replacingOccurrences(of: ".png", with: "").replacingOccurrences(of: "@3x", with: "")
            .replacingOccurrences(of: "-dark", with: "")
        let still = root.appendingPathComponent("iOS/Shared/Brand.xcassets/\(set).imageset").appendingPathComponent(file)
        return FileManager.default.fileExists(atPath: still.path) ? still : nil
    }
    #endif
}
