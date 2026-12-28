
// MARK: - Jug stills harness
//
// Source of the offscreen jug renders in design/brand-art/jug. It is NOT part of the app or of its
// committed tests: design/brand-art/tools/render-jug-stills.sh appends this file to
// iOS/DailyChallengeTests/JugStageTests.swift, runs this one test inside the app on a simulator and
// then restores that file. Appending (rather than adding a file) leaves the Xcode project alone.
//
// What it does: loads the app's own jug through `JugStage.load()` (the model, the materials, the key
// light, the studio light and the camera position are the app's, untouched), puts one pose from
// `JugClips.bin` on the skeleton, and draws it with RealityKit's `RealityRenderer` into a texture,
// which is saved as it comes. The plan (a JSON file) says which poses, at what size, on what ground.

import CoreGraphics
import ImageIO
import Metal
import UIKit
import UniformTypeIdentifiers

private struct JugStillsPlan: Decodable {
    struct Shot: Decodable {
        var name: String
        /// The day's water, of a 4,000 ml goal: the level and whether water is drawn at all.
        var millilitres: Int
        /// The stage's look for a dark card (pale glass) instead of a light one (blue glass).
        var dark: Bool?
        /// A body move from JugClips.bin and the moment in it, in seconds. Default: Idle at 0.
        var move: String?
        var time: Float?
        /// The expression, fully on. Default: the move's own, or Open.
        var face: String?
        /// The moment in the eyes' idle glance (Eyes_LookAround), in seconds. Default 0.
        var gaze: Float?
        /// The two waves on the water, about -1...1. Defaults: 0 and 0.9 (the app's still surface).
        var slosh: Float?
        var ripple: Float?
        /// Red, green, blue, alpha (0...1) behind the jug. Default: the plan's.
        var background: [Double]?
        /// These replace the plan's for one picture (used to find the settings that match the app).
        var toneMapping: Bool?
        var multisample: Bool?
        var lighting: String?
        /// Adds three small unlit squares (pure red, green, blue) in the top left corner, to read
        /// back what the renderer does to a known colour.
        var probe: Bool?
        /// Joints shrunk to nothing, with all that hangs on them: ["hip_L", "hip_R", "foot_L", "foot_R"]
        /// takes the legs and boots away (for the retouch of the empty glass, see jug_stills.py).
        var hide: [String]?
    }

    /// The picture in pixels, and how many of them make one of the app's points. The app's own
    /// drawn area (176 x 196 points) sits in the middle of the picture, whatever its size.
    var width: Int
    var height: Int
    var pixelsPerPoint: Double
    var background: [Double]?
    /// Defaults: tone mapping as the renderer has it, 4x multisampling on, an sRGB texture.
    var toneMapping: Bool?
    var multisample: Bool?
    var linearTexture: Bool?
    /// "components": the studio light as the stage attached it. "renderer": the same picture given
    /// to the renderer as its own light. "both": both.
    var lighting: String?
    var frames: Int?
    var shots: [Shot]
}

private struct JugStillsFailure: Error, CustomStringConvertible {
    var description: String
    init(_ description: String) { self.description = description }
}

@Suite struct JugStillsRender {
    @MainActor @Test func render() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let planPath = environment["JUG_STILLS_PLAN"], let outPath = environment["JUG_STILLS_OUT"] else {
            Issue.record("Set TEST_RUNNER_JUG_STILLS_PLAN and TEST_RUNNER_JUG_STILLS_OUT (see render-jug-stills.sh).")
            return
        }
        let plan = try JSONDecoder().decode(JugStillsPlan.self, from: Data(contentsOf: URL(fileURLWithPath: planPath)))
        let out = URL(fileURLWithPath: outPath, isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let movesFile = try #require(Bundle.main.url(forResource: "JugClips", withExtension: "bin"))
        let library = try JugClipLibrary(data: Data(contentsOf: movesFile))
        let device = try #require(MTLCreateSystemDefaultDevice())

        var report: [String] = []
        for shot in plan.shots {
            let line = try await Self.draw(shot, plan: plan, library: library, device: device, into: out)
            report.append(line)
        }
        try report.joined(separator: "\n").appending("\n")
            .write(to: out.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
    }

    @MainActor private static func draw(_ shot: JugStillsPlan.Shot, plan: JugStillsPlan, library: JugClipLibrary,
                                        device: any MTLDevice, into out: URL) async throws -> String {
        // The app's stage, told the day the way Today tells it. Reduce Motion: it stands still.
        let stage = JugStage()
        let nothing = JugStage.Day(millilitres: 0, goal: 4_000, reduceMotion: false, visible: true)
        stage.dayChanged(from: nothing, to: JugStage.Day(millilitres: shot.millilitres, goal: 4_000, reduceMotion: true,
                                                         visible: true, dark: shot.dark ?? false))
        guard let root = await stage.load(), stage.phase == .ready else {
            throw JugStillsFailure("\(shot.name): the app's jug did not load")
        }

        // The pose: one moment of a body move, an expression fully on, a moment of the glance.
        let moveName = shot.move ?? JugDirector.idle
        guard let move = library.clips[moveName], move.layer == .body else {
            throw JugStillsFailure("\(shot.name): no body move named \(moveName)")
        }
        var pose = library.rest
        library.sample(move, at: shot.time ?? 0, into: &pose)
        let faceName = shot.face ?? move.face ?? JugDirector.open
        guard let face = library.clips["Face_\(faceName)"] else {
            throw JugStillsFailure("\(shot.name): no expression named \(faceName)")
        }
        library.sample(face, at: library.duration(of: face), into: &pose)
        if let glance = library.clips[library.gazeClip] { library.sample(glance, at: shot.gaze ?? 0, into: &pose) }
        for name in shot.hide ?? [] {
            guard let joint = library.jointNames.firstIndex(of: name) else {
                throw JugStillsFailure("\(shot.name): no joint named \(name) to hide")
            }
            pose[joint].scale = .zero
        }

        var skinned: ModelEntity?
        var shaped: Entity?
        var camera: Entity?
        var studio: Entity?
        var waiting: [Entity] = [root]
        while let entity = waiting.popLast() {
            waiting.append(contentsOf: entity.children)
            if skinned == nil, let model = entity as? ModelEntity, !model.jointNames.isEmpty { skinned = model }
            if shaped == nil, entity.components[BlendShapeWeightsComponent.self] != nil { shaped = entity }
            if entity.components[PerspectiveCameraComponent.self] != nil { camera = entity }
            if entity.components[ImageBasedLightComponent.self] != nil { studio = entity }
        }
        guard let skinned, let shaped, let camera else {
            throw JugStillsFailure("\(shot.name): the stage has no skinned model, water shapes or camera")
        }
        var transforms = skinned.jointTransforms
        for (index, path) in skinned.jointNames.enumerated() {
            let name = String(path.split(separator: "/").last ?? "")
            guard let source = library.jointNames.firstIndex(of: name) else {
                throw JugStillsFailure("\(shot.name): the moves have no joint \(name)")
            }
            let joint = pose[source]
            transforms[index] = Transform(scale: joint.scale,
                                          rotation: simd_quatf(ix: joint.rotation.x, iy: joint.rotation.y,
                                                               iz: joint.rotation.z, r: joint.rotation.w),
                                          translation: joint.translation)
        }
        skinned.jointTransforms = transforms

        // The water's surface, by the app's own tables. Whether water is drawn at all was decided by
        // the stage from the millilitres.
        let level = JugDirector.progress(millilitres: shot.millilitres, goal: 4_000) * library.water.designFill
        let weights = library.water.weights(fill: level, slosh: shot.slosh ?? 0, ripple: shot.ripple ?? 0.9)
        if var component = shaped.components[BlendShapeWeightsComponent.self], var shapes = component.weightSet.default {
            for (index, name) in shapes.weightNames.enumerated() where index < shapes.weights.endIndex {
                if let source = library.water.shapes.firstIndex(where: { name == $0 || name.hasSuffix($0) }) {
                    shapes.weights[index] = weights[source]
                }
            }
            component.weightSet.default = shapes
            shaped.components.set(component)
        }

        // The app's camera stays where it is and looks where it looks. Only its field of view changes,
        // to take in the whole picture at the asked density: the app shows 196 points of height in 20
        // degrees (a wider view from the same place shows the same jug, with more room around it).
        guard var lens = camera.components[PerspectiveCameraComponent.self] else {
            throw JugStillsFailure("\(shot.name): the camera has no lens")
        }
        let appFieldOfView = Double(lens.fieldOfViewInDegrees)
        let focalPoints = Double(JugStage.viewSize.height) / 2 / tan(appFieldOfView / 2 * .pi / 180)
        let heightPoints = Double(plan.height) / plan.pixelsPerPoint
        lens.fieldOfViewInDegrees = Float(2 * atan(heightPoints / 2 / focalPoints) * 180 / .pi)
        camera.components.set(lens)

        let renderer = try RealityRenderer()
        renderer.entities.append(root)
        renderer.activeCamera = camera
        if shot.probe ?? false {
            let colours: [UIColor] = [UIColor(red: 1, green: 0, blue: 0, alpha: 1), UIColor(red: 0, green: 1, blue: 0, alpha: 1),
                                      UIColor(red: 0, green: 0, blue: 1, alpha: 1)]
            for (index, colour) in colours.enumerated() {
                let square = ModelEntity(mesh: .generatePlane(width: 0.02, height: 0.02), materials: [UnlitMaterial(color: colour)])
                square.position = SIMD3<Float>(-0.11 + 0.025 * Float(index), 0.27, 0)
                root.addChild(square)
            }
        }
        let lighting = shot.lighting ?? plan.lighting ?? "components"
        if lighting != "components", let studio, let light = studio.components[ImageBasedLightComponent.self],
           case .single(let environment) = light.source {
            renderer.lighting.resource = environment
            renderer.lighting.intensityExponent = light.intensityExponent
            if lighting == "renderer" {
                var all: [Entity] = [root]
                while let entity = all.popLast() {
                    all.append(contentsOf: entity.children)
                    entity.components.remove(ImageBasedLightReceiverComponent.self)
                }
            }
        }
        let toneMappingBefore = renderer.cameraSettings.isToneMappingEnabled
        if let toneMapping = shot.toneMapping ?? plan.toneMapping { renderer.cameraSettings.isToneMappingEnabled = toneMapping }
        renderer.cameraSettings.antialiasing = shot.multisample ?? plan.multisample ?? true ? .multisample4X : .none
        let ground = shot.background ?? plan.background ?? [0, 0, 0, 0]
        guard ground.count == 4, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let colour = CGColor(colorSpace: space, components: ground.map { CGFloat($0) }) else {
            throw JugStillsFailure("\(shot.name): a background is four numbers")
        }
        renderer.cameraSettings.colorBackground = .color(colour)

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: plan.linearTexture ?? false ? .rgba8Unorm : .rgba8Unorm_srgb,
            width: plan.width, height: plan.height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw JugStillsFailure("\(shot.name): no texture of \(plan.width) x \(plan.height)")
        }
        let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: texture))
        // More than one frame: the skeleton and the blend shapes reach the mesh on an update.
        for _ in 0..<max(plan.frames ?? 4, 1) {
            let failure: String? = await withCheckedContinuation { waiting in
                do {
                    try renderer.updateAndRender(deltaTime: 1.0 / 60, cameraOutput: output,
                                                 onComplete: { _ in waiting.resume(returning: nil) })
                } catch {
                    waiting.resume(returning: String(describing: error))
                }
            }
            if let failure { throw JugStillsFailure("\(shot.name): \(failure)") }
        }

        // The texture as it is: red, green, blue, alpha, a byte each. Nothing is multiplied or divided
        // here; design/brand-art/tools/jug_stills.py reads these files knowing what the renderer wrote.
        var bytes = [UInt8](repeating: 0, count: plan.width * plan.height * 4)
        texture.getBytes(&bytes, bytesPerRow: plan.width * 4,
                         from: MTLRegionMake2D(0, 0, plan.width, plan.height), mipmapLevel: 0)
        let file = out.appendingPathComponent("\(shot.name).png")
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: plan.width, height: plan.height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: plan.width * 4, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw JugStillsFailure("\(shot.name): the picture could not be made") }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw JugStillsFailure("\(shot.name): \(file.path) could not be written")
        }
        renderer.entities.removeAll()
        let floor = Double(plan.height) / 2 + (Double(JugStage.viewSize.height) / 2 - Double(JugStage.floorInset)) * plan.pixelsPerPoint
        return "\(shot.name)\tmove=\(moveName)@\(shot.time ?? 0)\tface=\(faceName)\tml=\(shot.millilitres)\tlevel=\(level)"
            + "\tfov=\(lens.fieldOfViewInDegrees)\tappFov=\(appFieldOfView)\tfloorY=\(floor)"
            + "\tcentreOffsetPx=\(Double(JugStage.centreOffset) * plan.pixelsPerPoint)"
            + "\ttoneMapping=\(renderer.cameraSettings.isToneMappingEnabled) (default \(toneMappingBefore))\tlighting=\(lighting)"
    }
}
