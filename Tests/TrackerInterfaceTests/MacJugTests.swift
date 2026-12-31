import AppKit
import Foundation
import Metal
import RealityKit
import simd
import SwiftUI
import Testing
@testable import DailyChallengeProof

// The iPhone's 3D jug on the Mac (Sources/DailyChallengeProof/Jug): the model and its moves load
// and fit, the pose and the water reach the model, a frame is drawn offscreen, and a jug that cannot
// be drawn leaves the still picture. No window is put on screen, and nothing here touches an
// account, the Keychain or real data: the jug knows only a number of millilitres.
//
// The moves, the director and the water have their own tests beside the iPhone app
// (iOS/DailyChallengeTests/JugCharacterTests, JugWaterTests); the Mac compiles the same sources.

let macJugCheckout = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()

@available(macOS 15, *)
private let emptyDay = MacJugStage.Day(millilitres: 0, goal: 4_000, reduceMotion: false, visible: true)
@available(macOS 15, *)
private let someDay = MacJugStage.Day(millilitres: 3_150, goal: 4_000, reduceMotion: false, visible: true)

private func bundledMoves() throws -> JugClipLibrary {
    let file = try #require(MacJugAssets.url(MacJugAssets.moves.name, extension: MacJugAssets.moves.extension))
    return try JugClipLibrary(data: Data(contentsOf: file))
}

@MainActor private func skinned(in root: Entity) -> ModelEntity? {
    var waiting = [root]
    while let entity = waiting.popLast() {
        if let model = entity as? ModelEntity, !model.jointNames.isEmpty { return model }
        waiting.append(contentsOf: entity.children)
    }
    return nil
}

@MainActor private func named(_ name: String, in root: Entity) -> Entity? {
    var waiting = [root]
    while let entity = waiting.popLast() {
        if entity.name == name { return entity }
        waiting.append(contentsOf: entity.children)
    }
    return nil
}

/// The ids of every part of every mesh under `root`.
@MainActor private func parts(in root: Entity) -> [String] {
    var found: [String] = []
    var waiting = [root]
    while let entity = waiting.popLast() {
        waiting.append(contentsOf: entity.children)
        found += entity.components[ModelComponent.self]?.mesh.contents.models.flatMap(\.parts).map(\.id) ?? []
    }
    return found
}

@MainActor private func joint(_ name: String, of model: ModelEntity) throws -> Transform {
    let index = try #require(model.jointNames.firstIndex { $0.split(separator: "/").last.map(String.init) == name })
    return model.jointTransforms[index]
}

/// A picture drawn offscreen, as the renderer wrote it into a texture of the layer's own format:
/// blue, green, red and alpha, a byte each, the colour already multiplied by alpha.
struct MacJugShot {
    let width: Int
    let height: Int
    let bytes: [UInt8]

    func pixel(_ x: Int, _ y: Int) -> (red: Int, green: Int, blue: Int, alpha: Int) {
        let at = (y * width + x) * 4
        return (Int(bytes[at + 2]), Int(bytes[at + 1]), Int(bytes[at]), Int(bytes[at + 3]))
    }

    /// Pixels that are the jug's water or its solid blue parts: solid (the empty glass lets the
    /// ground through) and a strong blue that nothing else of the jug has.
    func isBlue(_ x: Int, _ y: Int) -> Bool {
        let pixel = pixel(x, y)
        return pixel.alpha > 240 && pixel.blue > 150 && pixel.red < 130 && pixel.blue > pixel.green + 50
    }
}

/// Draws the stage as the canvas draws it (`MacJugStage.makeRenderer`), into a texture instead of a
/// layer. Nil where the Mac has no Metal device: the caller has nothing to look at and says so.
@available(macOS 15, *)
@MainActor func macJugShot(of stage: MacJugStage, width: Int, height: Int, frames: Int = 4) async throws -> MacJugShot? {
    guard let device = MTLCreateSystemDefaultDevice() else { return nil }
    let renderer = try #require(try stage.makeRenderer())
    defer { renderer.entities.removeAll() }
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: width,
                                                              height: height, mipmapped: false)
    descriptor.usage = [.renderTarget, .shaderRead]
    descriptor.storageMode = device.hasUnifiedMemory ? .shared : .managed
    let texture = try #require(device.makeTexture(descriptor: descriptor))
    let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: texture))
    // More than one frame: the skeleton and the water reach the meshes on an update.
    for _ in 0..<frames {
        try await withCheckedThrowingContinuation { (waiting: CheckedContinuation<Void, any Error>) in
            do {
                try renderer.updateAndRender(deltaTime: 1.0 / 60, cameraOutput: output, onComplete: { _ in waiting.resume() })
            } catch {
                waiting.resume(throwing: error)
            }
        }
    }
    if texture.storageMode == .managed { bringBack(texture, on: device) }
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
    return MacJugShot(width: width, height: height, bytes: bytes)
}

/// A Mac whose graphics chip has memory of its own: the picture is fetched from it before it is read.
private func bringBack(_ texture: any MTLTexture, on device: any MTLDevice) {
    guard let commands = device.makeCommandQueue()?.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else { return }
    blit.synchronize(resource: texture)
    blit.endEncoding()
    commands.commit()
    commands.waitUntilCompleted()
}

/// A jug standing still with `millilitres` in it, loaded and posed.
@available(macOS 15, *)
@MainActor func macJugStanding(millilitres: Int, goal: Int = 4_000, dark: Bool = false) async throws -> MacJugStage {
    let stage = MacJugStage()
    let nothing = MacJugStage.Day(millilitres: 0, goal: goal, reduceMotion: false, visible: true)
    stage.dayChanged(from: nothing, to: MacJugStage.Day(millilitres: millilitres, goal: goal, reduceMotion: true,
                                                        visible: true, dark: dark))
    _ = try #require(await stage.load(), "the jug did not load")
    return stage
}

// MARK: The shared sources and the files

@Test func theMacCompilesTheIPhonesOwnJugSourcesThroughRelativeLinks() throws {
    let mac = macJugCheckout.appendingPathComponent("Sources/DailyChallengeProof/Jug")
    let phone = macJugCheckout.appendingPathComponent("iOS/DailyChallenge/Jug")
    // The moves, the director and the water are the iPhone's files, not copies: what the iPhone's
    // jug is taught, the Mac's knows at its next build.
    for file in ["JugClips.swift", "JugDirector.swift", "JugWater.swift"] {
        let link = try FileManager.default.destinationOfSymbolicLink(atPath: mac.appendingPathComponent(file).path)
        #expect(link == "../../../iOS/DailyChallenge/Jug/\(file)")
        #expect(try Data(contentsOf: mac.appendingPathComponent(file)) == Data(contentsOf: phone.appendingPathComponent(file)))
    }
}

@MainActor @Test func everyFileOfTheJugIsFoundAndAMissingOneIsNothingRatherThanACrash() throws {
    #expect(MacJugAssets.url(MacJugAssets.model.name, extension: MacJugAssets.model.extension) != nil)
    #expect(MacJugAssets.url(MacJugAssets.moves.name, extension: MacJugAssets.moves.extension) != nil)
    #expect(MacJugAssets.fills.count == 9 && MacJugAssets.poses.count == 5)
    // What the built app is given is what the code asks for: the build copies every name, and stops
    // when a file is missing.
    let build = try String(contentsOf: macJugCheckout.appendingPathComponent("scripts/build-proof.sh"), encoding: .utf8)
    #expect(build.contains("Jug.usdz") && build.contains("JugClips.bin"))
    for name in MacJugAssets.fills + MacJugAssets.poses {
        #expect(build.contains(name), "scripts/build-proof.sh does not copy \(name)")
        for dark in [false, true] {
            #expect(MacJugAssets.url(MacJugAssets.pictureFile(name, dark: dark), extension: "png") != nil, "\(name), dark \(dark)")
            // Every still is the iPhone's 3x picture, in the shape the layout gives it.
            let picture = try #require(MacJugAssets.picture(name, dark: dark), "\(name), dark \(dark)")
            #expect(picture.width == 604 && picture.height == 780)
            let shape = MacJugView.Still.size.width / MacJugView.Still.size.height
            #expect(abs(CGFloat(picture.width) / CGFloat(picture.height) - shape) < 0.001)
        }
    }
    // The two looks are two pictures.
    let light = try #require(MacJugAssets.picture("JugFill4", dark: false)?.dataProvider?.data as Data?)
    let dark = try #require(MacJugAssets.picture("JugFill4", dark: true)?.dataProvider?.data as Data?)
    #expect(light != dark)
    // A name there is no file for: nothing, twice (the second answer is remembered), in both looks.
    #expect(MacJugAssets.url("JugNowhere", extension: "usdz") == nil)
    #expect(MacJugAssets.picture("JugNowhere", dark: false) == nil)
    #expect(MacJugAssets.picture("JugNowhere", dark: true) == nil)
    #expect(MacJugAssets.picture("JugNowhere", dark: true) == nil)
    // And the picture view for it takes no room and draws nothing.
    #expect(NSHostingView(rootView: MacJugPicture(name: "JugNowhere")).fittingSize == .zero)
    #expect(NSHostingView(rootView: MacJugPicture(name: "JugNowhere", height: 170)).fittingSize == .zero)
    // One that is there stands in the jug's slot.
    let slot = MacJugView.Layout(height: 170).slot
    let cheer = NSHostingView(rootView: MacJugPicture(name: "JugCheer", height: 170)).fittingSize
    // (AppKit rounds what a hosted view asks for to whole pixels.)
    #expect(abs(cheer.width - slot.width) < 1 && abs(cheer.height - slot.height) < 1)
}

@Test func theBuiltAppsOwnFolderComesFirstAndAReleaseBuildLooksNowhereElse() throws {
    // An app's resources as scripts/build-proof.sh lays them out, with one file of the jug's in them.
    let resources = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let folder = resources.appendingPathComponent(MacJugAssets.folder, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: resources) }
    try Data("moves".utf8).write(to: folder.appendingPathComponent("JugClips.bin"))
    #expect(MacJugAssets.url("JugClips", extension: "bin", resources: resources)?.path
        == folder.appendingPathComponent("JugClips.bin").path)
    // Not in the app: a Debug build (this one) reads the checkout; a release build has nothing.
    let model = MacJugAssets.url("Jug", extension: "usdz", resources: resources)
    #expect(model?.path == macJugCheckout.appendingPathComponent("iOS/DailyChallenge/Jug/Jug.usdz").path)
    #expect(MacJugAssets.url("JugNowhere", extension: "bin", resources: resources) == nil)
}

/// Opt-in: `DAILY_CHALLENGE_JUG_APP=<path to a built Daily Challenge.app>`. Nothing is launched: the
/// bundle's files are read where `MacJugAssets` looks for them, and the jug is loaded from them.
@available(macOS 15, *)
@MainActor @Test func aBuiltAppCarriesEveryFileOfTheJugAndTheJugLoadsFromThem() async throws {
    guard let app = ProcessInfo.processInfo.environment["DAILY_CHALLENGE_JUG_APP"] else { return }
    let resources = URL(fileURLWithPath: app, isDirectory: true).appendingPathComponent("Contents/Resources", isDirectory: true)
    let folder = resources.appendingPathComponent(MacJugAssets.folder, isDirectory: true)
    func carried(_ name: String, _ ext: String) throws -> URL {
        let file = try #require(MacJugAssets.url(name, extension: ext, resources: resources), "\(name).\(ext)")
        #expect(file.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path,
                "\(name).\(ext) was found outside the app, at \(file.path)")
        // The app's copy is the checkout's file.
        let ours = try #require(MacJugAssets.url(name, extension: ext, resources: nil))
        #expect(try Data(contentsOf: file) == Data(contentsOf: ours), "\(name).\(ext)")
        return file
    }
    let model = try carried(MacJugAssets.model.name, MacJugAssets.model.extension)
    let moves = try carried(MacJugAssets.moves.name, MacJugAssets.moves.extension)
    for name in MacJugAssets.fills + MacJugAssets.poses {
        for dark in [false, true] { _ = try carried(MacJugAssets.pictureFile(name, dark: dark), "png") }
    }
    // Those 30 and nothing else.
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 30)
    let stage = MacJugStage(files: { MacJugStage.Files(model: model, moves: moves) })
    #expect(await stage.load() != nil)
    #expect(stage.phase == .ready)
    #expect(stage.fit?.missingJoints == [] && stage.fit?.missingParts == [] && stage.fit?.water == [] && stage.fit?.joints == 50)
}

// MARK: The layout and the words

@MainActor @Test func theSlotTheStandInAndTheWordsAreTheIPhones() {
    // The iPhone's standard slot, scaled by the height asked for.
    let standard = MacJugView.Layout(height: 140)
    #expect(standard.scale == 1)
    #expect(standard.slot == CGSize(width: 128, height: 140))
    #expect(standard.view == CGSize(width: 176, height: 196))
    #expect(abs(standard.shadow.width - 55) < 1e-4 && abs(standard.shadowOffset.width + 5.3125) < 1e-4)
    #expect(standard.shadowOffset.height == -5.5)
    let popup = MacJugView.Layout(height: MacJugView(millilitres: 0).height)
    #expect(MacJugView(millilitres: 0).height == 170)
    #expect(abs(popup.slot.width - 128 * 170 / 140) < 1e-9 && popup.slot.height == 170)
    #expect(abs(popup.view.height - 238) < 1e-9)
    // The still covers the live model exactly: as wide as the slot, 0.8 points above its bottom edge.
    #expect(abs(popup.still.width - popup.slot.width) < 1e-9)
    #expect(abs(popup.still.height - 1_240 / 7.5 * 170 / 140) < 1e-9)
    #expect(abs(popup.stillLift - 0.8 * 170 / 140) < 1e-9)
    // Which still stands in: none of the water only at nothing, the full jug only from the goal on,
    // the nearest eighth between, a tie going up.
    let name = MacJugView.Still.name
    #expect(name(0, 4_000) == "JugFill0" && name(1, 4_000) == "JugFill1" && name(249, 4_000) == "JugFill1")
    #expect(name(2_250, 4_000) == "JugFill5" && name(2_249, 4_000) == "JugFill4")
    #expect(name(3_999, 4_000) == "JugFill7" && name(4_000, 4_000) == "JugFill8" && name(4_900, 4_000) == "JugFill8")
    #expect(name(1_500, 3_000) == "JugFill4" && name(450, 0) == "JugFill0")
    // VoiceOver.
    #expect(MacJugView.spokenName(goal: 4_000) == "Four-litre water jug")
    #expect(MacJugView.spokenName(goal: 3_000) == "Water jug")
    #expect(MacJugView.spokenValue(millilitres: 3_150, goal: 4_000) == "3150 of \(4_000.formatted()) millilitres")
    #expect(MacJugView.spokenValue(millilitres: 4_050, goal: 4_000) == "4050 of \(4_000.formatted()) millilitres, goal exceeded")
    #expect(MacJugView.spokenValue(millilitres: 4_000, goal: 4_000) == "4000 of \(4_000.formatted()) millilitres")
    // A look at a point a slot's height to the right of the eyes turns them as far as they go.
    let far = MacJugView.gaze(toward: CGPoint(x: popup.eyes.x + 400, y: popup.eyes.y), in: popup)
    #expect(abs(far.x - MacJugView.farthestLook) < 1e-6 && far.y == 0)
}

// MARK: The model on the Mac

@available(macOS 15, *)
@MainActor @Test func theModelAndItsMovesLoadOnTheMacWithEveryJointAndPartAndTheWaterFitsItsGlass() async throws {
    let stage = MacJugStage()
    let root = await stage.load()
    #expect(root != nil)
    #expect(stage.phase == .ready)
    let fit = try #require(stage.fit)
    #expect(fit.missingJoints == [])
    #expect(fit.joints == 50)
    #expect(fit.missingParts == [])
    // The vessel the moves file describes lies in this model's glass, the right way up.
    #expect(fit.water == [])
    // What the water costs to draw: the wall's two triangles a cell and the surface's fan; and the
    // pieces that can run over.
    #expect(fit.waterTriangles == 36 * 72 * 2 + 72)
    #expect(fit.spillTriangles == 9 * 224)
    // Loading again answers with the same jug.
    #expect(await stage.load() === root)
    // The model's own water (a ball that could not reach the neck) is not drawn.
    let all = try #require(root)
    #expect(parts(in: all).contains("Jug_Glass"))
    #expect(parts(in: all).contains("Jug_Handle") && parts(in: all).contains("Jug_Drop"))
    #expect(!parts(in: all).contains("Jug_Water"))
    #expect(named("JugWater", in: all) != nil)
    // Eight pieces to fall, and the puddle they leave.
    #expect(named("JugSpill", in: all)?.children.count == JugSpill.pieces + 1)
    #expect(named("JugPuddle", in: all)?.isEnabled == false)
    // Every move, face and blink the director may ask for is in the file.
    let moves = try bundledMoves()
    for move in JugMove.allCases { #expect(moves.clips[move.rawValue]?.layer == .body, "\(move)") }
    for expression in JugExpression.allCases { #expect(moves.faces[expression.rawValue] != nil, "\(expression)") }
}

@available(macOS 15, *)
@MainActor @Test func theStandingPoseOnTheModelIsTheDirectorsJointForJointAndItsWaterStandsAtTheBrim() async throws {
    let moves = try bundledMoves()
    // Reduce Motion and a full day: one pose, with nothing left to time.
    let stage = MacJugStage()
    stage.dayChanged(from: emptyDay, to: MacJugStage.Day(millilitres: 4_000, goal: 4_000, reduceMotion: true, visible: true))
    let root = try #require(await stage.load())
    let model = try #require(skinned(in: root))
    // The still picture stays until the renderer has shown two frames of the model.
    #expect(!stage.hasDrawn)
    stage.presented(1)
    #expect(!stage.hasDrawn)
    stage.presented(2)
    #expect(stage.hasDrawn)
    var director = try #require(JugDirector(library: moves, progress: 1))
    director.reduceMotion = true
    let want = director.advance(by: 0)

    #expect(model.jointNames.count == 50)
    for (index, path) in model.jointNames.enumerated() {
        let name = String(path.split(separator: "/").last ?? "")
        let source = try #require(moves.jointNames.firstIndex(of: name), "\(path)")
        let got = model.jointTransforms[index], joint = want.joints[source]
        #expect(simd_distance(got.translation, joint.translation) < 1e-5, "\(name)")
        #expect(abs(abs(simd_dot(got.rotation.vector, joint.rotation)) - 1) < 1e-4, "\(name)")
        #expect(simd_distance(got.scale, joint.scale) < 1e-5, "\(name)")
    }
    // The water is where the director says the glass is, and full to the brim.
    let water = try #require(named("JugWater", in: root))
    #expect(water.isEnabled)
    #expect(water.parent?.components[ModelComponent.self]?.mesh.contents.models.flatMap(\.parts)
        .contains { $0.id == "Jug_Glass" } == true)
    let placed = water.transform.matrix
    for column in 0..<4 {
        #expect(simd_distance(placed[column], want.vessel[column]) < 1e-5, "column \(column)")
    }
    #expect(stage.fill == 1)
    #expect(abs(want.water.height - moves.water.brim) < 1e-3)
    // In the picture's own space the glass stands all but upright (the idle loop's first pose leans
    // it by under a degree), and its middle is the belly's: 0.11 m above the floor.
    let up = water.convert(direction: SIMD3<Float>(0, 1, 0), to: nil)
    #expect(simd_distance(up, SIMD3<Float>(0, 1, 0)) < 0.02)
    // The surface itself is level to the picture, whatever the glass does.
    let level = water.convert(direction: want.water.normal, to: nil)
    #expect(simd_distance(level, SIMD3<Float>(0, 1, 0)) < 1e-4)
    let middle = water.convert(position: SIMD3<Float>.zero, to: nil)
    #expect(simd_distance(middle, SIMD3<Float>(0, 0.110, 0)) < 2e-3)
    // Standing still, nothing more is drawn once the pose has been.
    var beats: [MacJugStage.Beat] = []
    for _ in 0..<12 { beats.append(stage.tick(1.0 / 60)) }
    #expect(beats.filter(\.draws).count <= 3)
    #expect(beats.last == MacJugStage.Beat(draws: false, rests: true))
}

// MARK: The level follows the water

/// The water mesh's points as they stand in the vessel's space, turned as its body is: the wall's
/// first, then the surface's edge and its middle.
@available(macOS 15, *)
@MainActor private func waterPoints(in root: Entity) throws -> [SIMD3<Float>] {
    let body = try #require(named("JugWaterBody", in: root))
    let mesh = try #require(body.components[ModelComponent.self]?.mesh.lowLevelMesh)
    var points: [SIMD3<Float>] = []
    mesh.withUnsafeBytes(bufferIndex: 0) { raw in
        let numbers = raw.bindMemory(to: Float.self)
        for vertex in 0..<(numbers.count / 6) {
            points.append(body.orientation.act(SIMD3(numbers[vertex * 6], numbers[vertex * 6 + 1], numbers[vertex * 6 + 2])))
        }
    }
    return points
}

@available(macOS 15, *)
@MainActor @Test func theLevelFollowsTheWaterOnTheModelFromEmptyToTheBrimAndNoHigher() async throws {
    let vessel = try bundledMoves().water
    let wall = vessel.rows * vessel.columns
    var last = -Float.infinity
    for millilitres in [0, 450, 1_350, 2_250, 3_150, 3_999, 4_000, 4_900] {
        let stage = try await macJugStanding(millilitres: millilitres)
        let root = try #require(stage.root)
        let water = try #require(named("JugWater", in: root))
        let share = min(1, Float(millilitres) / 4_000)
        #expect(stage.fill == share, "\(millilitres)")
        // Nothing drunk: no water is drawn at all.
        #expect(water.isEnabled == (millilitres > 0), "\(millilitres)")
        guard millilitres > 0 else { continue }
        // The mesh's surface, as it stands in the picture: level, at the height that share of the
        // glass's volume really reaches, and higher for every glass up to the goal.
        let surface = try waterPoints(in: root)[wall...].map { water.convert(position: $0, to: nil) }
        let heights = surface.map(\.y)
        let height = heights.reduce(0, +) / Float(heights.count)
        #expect(heights.allSatisfy { abs($0 - height) < 5e-5 }, "\(millilitres): the surface is not level")
        let floor = water.convert(position: SIMD3<Float>(0, vessel.floor, 0), to: nil).y
        #expect(abs((height - floor) - (vessel.height(share: share) - vessel.floor)) < 6e-4, "\(millilitres)")
        if millilitres <= 4_000 { #expect(height > last + (millilitres == 4_000 ? 0 : 0.004), "\(millilitres)") }
        // Past the goal the jug is no fuller than full.
        if millilitres > 4_000 { #expect(abs(height - last) < 1e-6) }
        last = height
    }
}

@available(macOS 15, *)
@MainActor @Test func aGlassRaisesTheLevelWithABounceAtSixtyFramesASecondAndTheJugIdlesAgainAtThirty() async throws {
    let stage = MacJugStage()
    let root = try #require(await stage.load())
    let model = try #require(skinned(in: root))
    let water = try #require(named("JugWater", in: root))
    #expect(!water.isEnabled)
    stage.presented(2)
    // Idling: the slow clock.
    #expect(stage.rate == MacJugStage.idleRate && MacJugStage.idleRate == 30 && MacJugStage.livelyRate == 60)
    #expect(stage.tick(1.0 / 30).rate == 30)

    let glass = MacJugStage.Day(millilitres: 450, goal: 4_000, reduceMotion: false, visible: true)
    stage.dayChanged(from: emptyDay, to: glass)
    #expect(stage.currentMove == JugDirector.glassMove)
    #expect(stage.rate == 60)
    let standing = model.jointTransforms
    var levels: [Float] = []
    for _ in 0..<45 {
        #expect(stage.tick(1.0 / 60) == MacJugStage.Beat(draws: true, rests: false, rate: 60))
        levels.append(stage.fill ?? -1)
    }
    #expect(model.jointTransforms != standing)
    #expect(water.isEnabled)
    // The level rises to its place and never overshoots.
    #expect(zip(levels, levels.dropFirst()).allSatisfy { $0 <= $1 })
    for _ in 0..<240 { stage.tick(1.0 / 60) }
    #expect(abs((stage.fill ?? 0) - 450.0 / 4_000) < 1e-4)
    #expect(stage.currentMove == JugDirector.idle)
    // Settled: the idle loop again, on the slow clock, and it never rests.
    let beat = stage.tick(1.0 / 30)
    #expect(beat.rate == 30 && !beat.rests)

    // The glass that reaches the goal is cheered; an entry undone only lowers the level.
    var goal = glass
    goal.millilitres = 4_000
    stage.dayChanged(from: glass, to: goal)
    #expect(stage.currentMove == JugDirector.goalMove)
    for _ in 0..<300 { stage.tick(1.0 / 60) }
    #expect(stage.fill == 1 && stage.currentMove == JugDirector.idle)
    stage.dayChanged(from: goal, to: glass)
    #expect(stage.currentMove == JugDirector.idle)
    for _ in 0..<300 { stage.tick(1.0 / 60) }
    #expect(abs((stage.fill ?? 0) - 450.0 / 4_000) < 1e-4)
}

@available(macOS 15, *)
@MainActor @Test func aClickMovesTheSkeletonAndAHiddenJugDoesNothingAtAll() async throws {
    let stage = MacJugStage()
    let root = try #require(await stage.load())
    let model = try #require(skinned(in: root))
    let standing = model.jointTransforms
    stage.tapped()
    #expect(stage.currentMove == JugDirector.tapMove)
    for _ in 0..<45 { #expect(stage.tick(1.0 / 60) == MacJugStage.Beat(draws: true, rests: false, rate: 60)) }
    #expect(model.jointTransforms != standing)

    // The popup closes: nothing is worked out and nothing is posed, however long it stays closed.
    var hidden = emptyDay
    hidden.visible = false
    stage.dayChanged(from: emptyDay, to: hidden)
    #expect(!stage.isVisible)
    let pose = model.jointTransforms, advances = stage.advances, poses = stage.poses
    for _ in 0..<120 { #expect(stage.tick(1.0 / 60) == MacJugStage.Beat()) }
    #expect(stage.advances == advances && stage.poses == poses && model.jointTransforms == pose)
    // Open again, it carries on.
    stage.dayChanged(from: hidden, to: emptyDay)
    #expect(stage.tick(1.0 / 60).draws)
    #expect(stage.advances == advances + 1)
}

@available(macOS 15, *)
@MainActor @Test func withReduceMotionTheJugStandsStillAndTheLevelChangesAtOnce() async throws {
    let still = MacJugStage.Day(millilitres: 1_350, goal: 4_000, reduceMotion: true, visible: true)
    let stage = MacJugStage()
    stage.dayChanged(from: emptyDay, to: still)
    let root = try #require(await stage.load())
    let model = try #require(skinned(in: root))
    stage.presented(2)
    // The real level from the first frame: no glide from the still picture's.
    #expect(stage.fill == 1_350.0 / 4_000)
    for _ in 0..<6 { stage.tick(1.0 / 60) }
    #expect(stage.tick(1.0 / 60) == MacJugStage.Beat(draws: false, rests: true))
    let pose = model.jointTransforms
    // A glass: no bounce, and the water is at its new level at once.
    var more = still
    more.millilitres = 1_800
    stage.dayChanged(from: still, to: more)
    #expect(stage.currentMove == JugDirector.idle)
    #expect(stage.fill == 1_800.0 / 4_000)
    var drawn = 0
    for _ in 0..<30 { if stage.tick(1.0 / 60).draws { drawn += 1 } }
    #expect(drawn >= 1 && drawn <= 3)
    #expect(stage.tick(1.0 / 60) == MacJugStage.Beat(draws: false, rests: true))
    #expect(model.jointTransforms == pose)
    // A click and a cue move nothing; past the goal no water flies.
    stage.tapped()
    stage.play(JugCue(.dance))
    #expect(stage.currentMove == JugDirector.idle)
    var over = more
    over.millilitres = 4_450
    stage.dayChanged(from: more, to: over)
    #expect(stage.fill == 1 && !stage.isSpilling && stage.currentMove == JugDirector.idle)
    #expect(named("JugSpill", in: root)?.children.allSatisfy { !$0.isEnabled || $0.name == "JugPuddle" } == true)
}

@available(macOS 15, *)
@MainActor @Test func savingPowerTheJugStandsStillIsDrawnOnlyWhenItChangesAndSpillsNothing() async throws {
    let low = MacJugStage.Day(millilitres: 3_600, goal: 4_000, reduceMotion: false, visible: true, saving: true)
    let stage = MacJugStage()
    stage.dayChanged(from: emptyDay, to: low)
    let root = try #require(await stage.load())
    let model = try #require(skinned(in: root))
    stage.presented(2)
    // The real level at once: no glide from the still picture's.
    #expect(stage.fill == 0.9)
    var beats: [MacJugStage.Beat] = []
    for _ in 0..<10 { beats.append(stage.tick(1.0 / 60)) }
    #expect(beats.filter(\.draws).count <= 3)
    #expect(beats.last == MacJugStage.Beat(draws: false, rests: true))
    let pose = model.jointTransforms, poses = stage.poses
    for _ in 0..<120 { #expect(!stage.tick(1.0 / 60).draws) }
    #expect(model.jointTransforms == pose && stage.poses == poses)
    // A click and a cue move nothing.
    stage.tapped()
    stage.play(JugCue(.dance))
    #expect(stage.currentMove == JugDirector.idle)
    // The glass over the goal: no cheer, no water in the air; the level eases up over a few frames
    // and the jug rests again.
    var over = low
    over.millilitres = 4_050
    stage.dayChanged(from: low, to: over)
    #expect(stage.currentMove == JugDirector.idle)
    #expect(!stage.isSpilling)
    var drawn = 0
    for _ in 0..<60 { if stage.tick(1.0 / 60).draws { drawn += 1 } }
    #expect(drawn > 3 && drawn < 45)
    #expect(stage.fill == 1)
    #expect(stage.tick(1.0 / 60) == MacJugStage.Beat(draws: false, rests: true))
    #expect(named("JugSpill", in: root)?.children.allSatisfy { !$0.isEnabled || $0.name == "JugPuddle" } == true)
    // Over its goal all the same: the puddle is there, and the drop at the lip hangs heavier.
    #expect(named("JugPuddle", in: root)?.isEnabled == true)
    #expect(try joint("drop", of: model).scale.x > 1.2)
    // Power is back: the jug idles again.
    var lively = over
    lively.saving = false
    stage.dayChanged(from: over, to: lively)
    #expect(stage.tick(1.0 / 30) == MacJugStage.Beat(draws: true, rests: false, rate: MacJugStage.idleRate))
    for _ in 0..<30 { stage.tick(1.0 / 30) }
    #expect(model.jointTransforms != pose)
}

@available(macOS 15, *)
@MainActor @Test func waterPastTheGoalRunsOverOnlyForAJugThatReactsToWater() async throws {
    let near = MacJugStage.Day(millilitres: 3_800, goal: 4_000, reduceMotion: false, visible: true)
    let stage = MacJugStage()
    stage.dayChanged(from: emptyDay, to: near)
    let root = try #require(await stage.load())
    let pieces = try #require(named("JugSpill", in: root)).children.filter { $0.name != "JugPuddle" }
    #expect(pieces.count == JugSpill.pieces)
    stage.presented(2)
    var over = near
    over.millilitres = 4_250
    stage.dayChanged(from: near, to: over)
    #expect(stage.currentMove == JugDirector.goalMove)
    #expect(stage.isSpilling)
    var flying = 0
    for _ in 0..<240 {
        stage.tick(1.0 / 60)
        flying = max(flying, pieces.count(where: \.isEnabled))
    }
    #expect(flying > 0 && flying <= JugSpill.pieces)
    #expect(pieces.allSatisfy { !$0.isEnabled })
    #expect(!stage.isSpilling)
    #expect(stage.fill == 1)
    // What stays: the puddle beside the jug.
    #expect(named("JugPuddle", in: root)?.isEnabled == true)

    // Told not to react, the same water only fills the jug.
    var quiet = near
    quiet.reactsToWater = false
    let other = MacJugStage()
    other.dayChanged(from: emptyDay, to: quiet)
    let otherRoot = try #require(await other.load())
    other.presented(2)
    var quietOver = quiet
    quietOver.millilitres = 4_250
    other.dayChanged(from: quiet, to: quietOver)
    #expect(other.currentMove == JugDirector.idle)
    #expect(!other.isSpilling)
    for _ in 0..<240 { other.tick(1.0 / 60) }
    #expect(other.fill == 1)
    #expect(named("JugSpill", in: otherRoot)?.children.allSatisfy { !$0.isEnabled || $0.name == "JugPuddle" } == true)
}

@available(macOS 15, *)
@MainActor @Test func theLiveJugTakesOverAtTheStillPicturesLevelAndAMoveAFaceAndALookReachTheModel() async throws {
    // 2,250 of 4,000 is a tie: the stand-in shows five eighths, and so do the first live frames.
    let day = MacJugStage.Day(millilitres: 2_250, goal: 4_000, reduceMotion: false, visible: true)
    let stage = MacJugStage()
    stage.dayChanged(from: emptyDay, to: day)
    // Asked for before the model is there: kept, and played once it is.
    stage.play(JugCue(.dance, then: .sleep))
    stage.wear(.happy)
    let root = try #require(await stage.load())
    let model = try #require(skinned(in: root))
    #expect(stage.fill == 0.625)
    #expect(stage.currentMove == JugMove.dance.rawValue)
    stage.tick(1.0 / 60)
    #expect(stage.fill == 0.625)
    // Two frames have been shown: the still picture goes, and the water glides to its own level.
    stage.presented(2)
    #expect(stage.hasDrawn)
    for _ in 0..<240 { stage.tick(1.0 / 60) }
    #expect(abs((stage.fill ?? 0) - 0.5625) < 1e-4)
    // A look turns the pupils' joints; letting go gives them back to the glance.
    let moves = try bundledMoves()
    let pupil = try #require(moves.joints(of: .gaze).first.map { moves.jointNames[$0] })
    stage.look(SIMD2<Float>(0.8, 0))
    for _ in 0..<30 { stage.tick(1.0 / 60) }
    let turned = try joint(pupil, of: model).rotation
    stage.look(nil)
    for _ in 0..<60 { stage.tick(1.0 / 60) }
    #expect(abs(simd_dot(try joint(pupil, of: model).rotation.vector, turned.vector)) < 0.9999)
}

// MARK: One frame, offscreen

@available(macOS 15, *)
@MainActor @Test func oneFrameOfTheLoadedJugDrawsOffscreenAndShowsTheJugOnNothing() async throws {
    let stage = try await macJugStanding(millilitres: 4_000)
    // The drawn area at twice its points, in the layer's own format.
    let width = 352, height = 392
    guard let shot = try await macJugShot(of: stage, width: width, height: height) else {
        print("oneFrameOfTheLoadedJugDrawsOffscreen: this Mac has no Metal device, so nothing was drawn or checked.")
        return
    }
    var solid = 0, clear = 0, blue = 0
    for y in 0..<height {
        for x in 0..<width {
            let alpha = shot.pixel(x, y).alpha
            if alpha > 250 { solid += 1 }
            if alpha == 0 { clear += 1 }
            if shot.isBlue(x, y) { blue += 1 }
        }
    }
    // Not empty: an eighth of the drawn area and more is the solid jug (19% on the Mac this was
    // written on), a tenth and more its water, handle and drop (13%).
    #expect(solid > width * height / 8, "\(solid) solid pixels of \(width * height)")
    #expect(blue > width * height / 10, "\(blue) blue pixels")
    // Drawn on nothing: the popup shows through around the jug, corners included.
    #expect(clear > width * height / 4, "\(clear) clear pixels")
    for corner in [(0, 0), (width - 1, 0), (0, height - 1), (width - 1, height - 1)] {
        #expect(shot.pixel(corner.0, corner.1).alpha == 0)
    }
    // The jug stands in the lower middle and the slot's headroom above it is free.
    #expect(shot.isBlue(width / 2 - 10, height * 2 / 3))
    #expect((0..<width).allSatisfy { shot.pixel($0, 20).alpha == 0 })
}

@available(macOS 15, *)
@MainActor @Test func inThePictureTheWaterStandsHigherForEveryGlassAndAnEmptyJugShowsNone() async throws {
    let width = 352, height = 392
    // A band across the glass: right of the eyes, inside the neck, clear of the handle.
    let columns = (width * 46 / 100)..<(width * 60 / 100)
    var tops: [Int] = []
    for millilitres in [0, 900, 2_250, 3_600, 4_000] {
        let stage = try await macJugStanding(millilitres: millilitres)
        guard let shot = try await macJugShot(of: stage, width: width, height: height) else {
            print("inThePictureTheWaterStandsHigherForEveryGlass: this Mac has no Metal device, so nothing was drawn or checked.")
            return
        }
        // The highest row in which the band is mostly water.
        let top = (0..<height).first { row in columns.count(where: { shot.isBlue($0, row) }) > columns.count / 2 }
        guard millilitres > 0 else {
            #expect(top == nil, "an empty jug shows water in row \(top ?? -1)")
            continue
        }
        tops.append(try #require(top, "\(millilitres) ml shows no water"))
    }
    // Rows count from the top: more water, a higher surface, by ten pixels and more a step.
    #expect(zip(tops, tops.dropFirst()).allSatisfy { $0 - $1 >= 10 }, "\(tops)")
}

// MARK: A jug that cannot be drawn leaves the still picture

/// What every jug that cannot be drawn comes to: the still picture's turn, for good, and nothing kept.
@available(macOS 15, *)
@MainActor private func expectTheStillPictureForGood(_ stage: MacJugStage, _ canvas: MacJugCanvasView? = nil) async {
    // `MacJugView` shows the still picture while `hasDrawn` is false and takes the canvas away once
    // the phase is `failed`.
    #expect(stage.phase == .failed)
    #expect(!stage.hasDrawn)
    // The model is let go, and the shadow is a standing jug's.
    #expect(stage.root == nil && stage.camera == nil)
    #expect(stage.currentMove == nil && stage.fill == nil)
    #expect(stage.lift == 0)
    #expect(try! stage.makeRenderer() == nil)
    // Left alone: whatever the screen tells the jug from now on, the Mac is asked for nothing.
    let asks = canvas?.asks
    stage.tapped()
    stage.play(JugCue(.jump))
    var more = someDay
    more.millilitres = 3_600
    stage.dayChanged(from: someDay, to: more)
    more.dark = true
    stage.dayChanged(from: someDay, to: more)
    stage.redraw()
    if let canvas {
        canvas.setFrameSize(NSSize(width: canvas.frame.width + 20, height: canvas.frame.height))
        canvas.wake()
        for step in 0..<6 { canvas.beat(at: 100 + Double(step) / 30) }
        #expect(canvas.asks == asks)
        #expect(!canvas.isRunning)
        #expect(canvas.rest == .cannotDraw)
    }
    #expect(stage.phase == .failed && !stage.hasDrawn)
    #expect(stage.tick(1.0 / 60) == MacJugStage.Beat(draws: false, rests: true))
    #expect(await stage.load() == nil)
    // The picture that stands in is the day's own: 3,600 of 4,000 is seven eighths.
    #expect(MacJugView.Still.name(millilitres: more.millilitres, goal: more.goal) == "JugFill7")
    #expect(MacJugAssets.picture("JugFill7", dark: true) != nil)
}

@available(macOS 15, *)
@MainActor @Test func aModelThatIsNotThereOrIsNotTheJugLeavesTheStillPicture() async throws {
    // No files at all.
    let nowhere = MacJugStage(files: { nil })
    nowhere.dayChanged(from: emptyDay, to: someDay)
    #expect(await nowhere.load() == nil)
    await expectTheStillPictureForGood(nowhere)
    // Moves that are not the jug's moves.
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let real = try #require(MacJugStage.bundled())
    let junk = folder.appendingPathComponent("JugClips.bin")
    try Data("not the moves".utf8).write(to: junk)
    let wrongMoves = MacJugStage(files: { MacJugStage.Files(model: real.model, moves: junk) })
    #expect(await wrongMoves.load() == nil)
    await expectTheStillPictureForGood(wrongMoves)
    // A model file that is no model.
    let broken = folder.appendingPathComponent("Jug.usdz")
    try Data("not a model".utf8).write(to: broken)
    let wrongModel = MacJugStage(files: { MacJugStage.Files(model: broken, moves: real.moves) })
    #expect(await wrongModel.load() == nil)
    await expectTheStillPictureForGood(wrongModel)
}

@available(macOS 15, *)
@MainActor @Test func aModelWhoseWaterCannotBeMadeLeavesTheStillPictureAndKeepsNothingOfTheModel() async throws {
    let stage = MacJugStage()
    stage.injected = .water
    stage.dayChanged(from: emptyDay, to: someDay)
    #expect(await stage.load() == nil)
    #expect(stage.fit?.water.count == 1)
    await expectTheStillPictureForGood(stage)
}

/// A canvas in no window on screen: the test answers for the window and beats the clock itself.
@available(macOS 15, *)
@MainActor private func canvas(for stage: MacJugStage, scale: CGFloat = 1) -> MacJugCanvasView {
    let canvas = MacJugCanvasView(stage: stage)
    canvas.sight = { nil }
    canvas.setFrameSize(NSSize(width: MacJugFraming.viewSize.width * scale, height: MacJugFraming.viewSize.height * scale))
    return canvas
}

/// Beats the canvas's clock `count` times, `rate` times a second from `start`, and gives the
/// renderer's own thread a moment after each to say that its frame is done.
@available(macOS 15, *)
@MainActor @discardableResult
private func beat(_ canvas: MacJugCanvasView, _ count: Int, rate: Double = 60, from start: Double) async -> Double {
    var now = start
    for _ in 0..<count {
        canvas.beat(at: now)
        now += 1 / rate
        try? await Task.sleep(for: .milliseconds(4))
    }
    return now
}

/// Beats the clock until the still picture has given way to the live jug (two frames shown), for a
/// few seconds at most: the renderer says on its own thread, in its own time, when a frame is done.
@available(macOS 15, *)
@MainActor private func beatUntilShown(_ stage: MacJugStage, _ canvas: MacJugCanvasView, from start: Double) async -> Double {
    var now = start
    for _ in 0..<600 where !stage.hasDrawn { now = await beat(canvas, 1, from: now) }
    return now
}

@available(macOS 15, *)
@MainActor @Test(arguments: [MacJugFault.layer, .renderer, .drawable])
func aJugTheMacCannotDrawGivesWayToTheStillPictureOnceAndAsksForNothingMore(_ fault: MacJugFault) async throws {
    let stage = MacJugStage()
    stage.injected = fault
    stage.dayChanged(from: emptyDay, to: someDay)
    _ = try #require(await stage.load())
    #expect(stage.phase == .ready)
    let canvas = canvas(for: stage)
    canvas.wake()
    await beat(canvas, 12, from: 1)
    // One ask for a renderer; with no picture to draw into, two asks for one, a beat apart.
    #expect(canvas.asks == (fault == .drawable ? 3 : 1))
    #expect(canvas.drawn == 0)
    await expectTheStillPictureForGood(stage, canvas)
}

@available(macOS 15, *)
@MainActor @Test func aFrameThatCannotBeDrawnBringsTheStillPictureBackOverAJugThatWasShowing() async throws {
    guard MTLCreateSystemDefaultDevice() != nil else {
        print("aFrameThatCannotBeDrawn: this Mac has no Metal device, so no jug was showing to begin with.")
        return
    }
    let stage = MacJugStage()
    stage.dayChanged(from: emptyDay, to: someDay)
    _ = try #require(await stage.load())
    let canvas = canvas(for: stage)
    canvas.wake()
    var now = await beatUntilShown(stage, canvas, from: 1)
    #expect(stage.hasDrawn && canvas.drawn >= 2)
    #expect(canvas.rest == nil)
    // From now on a frame throws.
    stage.injected = .frame
    stage.tapped()
    now = await beat(canvas, 6, from: now)
    await expectTheStillPictureForGood(stage, canvas)
}

// MARK: The canvas: seen or not, and how often

@available(macOS 15, *)
@MainActor @Test func theCanvasDrawsTheJugIntoItsLayerThirtyTimesASecondIdlingAndSixtyInAMove() async throws {
    guard MTLCreateSystemDefaultDevice() != nil else {
        print("theCanvasDrawsTheJugIntoItsLayer: this Mac has no Metal device, so the layer has nothing to draw with.")
        return
    }
    let stage = MacJugStage()
    stage.dayChanged(from: emptyDay, to: someDay)
    let canvas = canvas(for: stage)
    // Nothing loaded: the clock stands.
    canvas.wake()
    #expect(canvas.rest == .notLoaded && !canvas.isRunning && canvas.asks == 0)
    _ = try #require(await stage.load())
    // The stage woke the canvas: the clock runs, and the first beat only makes the renderer.
    #expect(canvas.isRunning && canvas.rest == nil)
    var now = await beat(canvas, 1, from: 1)
    #expect(canvas.asks == 1 && canvas.drawn == 0)
    // The still picture goes once two frames have been shown.
    now = await beatUntilShown(stage, canvas, from: now)
    #expect(stage.hasDrawn)
    // The idle loop: a display that calls 60 times a second is answered 30 times.
    for _ in 0..<60 { stage.tick(1.0 / 30) }   // past the hand-over from the still picture's level
    #expect(stage.rate == 30)
    now = await beat(canvas, 6, from: now)
    var advances = stage.advances, drawn = canvas.drawn
    now = await beat(canvas, 60, from: now)
    #expect((29...31).contains(stage.advances - advances), "\(stage.advances - advances) beats taken in a second of idling")
    #expect((29...31).contains(canvas.drawn - drawn), "\(canvas.drawn - drawn) frames drawn in a second of idling")
    // A click: every one of the display's 60 calls is taken while the wave plays.
    stage.tapped()
    now = await beat(canvas, 4, from: now)
    advances = stage.advances
    drawn = canvas.drawn
    now = await beat(canvas, 60, from: now)
    #expect((59...60).contains(stage.advances - advances), "\(stage.advances - advances) beats taken in a second of a move")
    #expect((59...60).contains(canvas.drawn - drawn), "\(canvas.drawn - drawn) frames drawn in a second of a move")
    // A screen that calls 120 times a second gets no more than 60 frames out of a move.
    advances = stage.advances
    now = await beat(canvas, 60, rate: 120, from: now)
    #expect((29...31).contains(stage.advances - advances), "\(stage.advances - advances) beats taken in half a second at 120 Hz")
    #expect(canvas.isRunning)
    canvas.close()
    #expect(!canvas.isRunning)
}

@available(macOS 15, *)
@MainActor @Test func theClockStopsWhileTheJugCannotBeSeenAndWhenNothingMoves() async throws {
    let stage = MacJugStage()
    stage.dayChanged(from: emptyDay, to: someDay)
    _ = try #require(await stage.load())
    // A view in no window is not seen, whatever the screen says.
    let lone = MacJugCanvasView(stage: stage)
    lone.setFrameSize(NSSize(width: 176, height: 196))
    lone.wake()
    #expect(lone.rest == .noWindow && !lone.isRunning)
    // In a window that is not on screen (closed, miniaturised, covered, on another Space) neither.
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 240, height: 260), styleMask: .borderless,
                          backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    window.contentView?.addSubview(lone)
    lone.wake()
    #expect(lone.rest == .windowHidden && !lone.isRunning)
    let before = (stage.advances, lone.asks)
    for step in 0..<30 { lone.beat(at: 1 + Double(step) / 60) }
    #expect(stage.advances == before.0 && lone.asks == before.1 && lone.drawn == 0)
    lone.removeFromSuperview()
    lone.close()

    // Each reason a jug in a window can have, answered for the window: nothing is asked of the Mac.
    let canvas = canvas(for: stage)
    for reason in [MacJugCanvasView.Rest.appHidden, .windowHidden, .noWindow] {
        canvas.sight = { reason }
        canvas.wake()
        #expect(canvas.rest == reason && !canvas.isRunning)
        for step in 0..<10 { canvas.beat(at: 2 + Double(step) / 60) }
        #expect(stage.advances == before.0 && canvas.asks == 0)
    }
    // The popup says it is closed (`\.trackerPopupVisible`).
    canvas.sight = { nil }
    var closed = someDay
    closed.visible = false
    stage.dayChanged(from: someDay, to: closed)
    #expect(canvas.rest == .hidden && !canvas.isRunning)
    for step in 0..<10 { canvas.beat(at: 3 + Double(step) / 60) }
    #expect(stage.advances == before.0 && canvas.asks == 0)
    // Open and in plain sight: the clock runs.
    stage.dayChanged(from: closed, to: someDay)
    #expect(canvas.rest == nil && canvas.isRunning)
    guard MTLCreateSystemDefaultDevice() != nil else { return }
    var now = await beatUntilShown(stage, canvas, from: 4)
    #expect(stage.advances > before.0 && canvas.drawn > 0)
    // Hidden in the middle of the idle loop: stopped at the next beat, and nothing more is drawn.
    canvas.sight = { .appHidden }
    canvas.beat(at: now)
    #expect(canvas.rest == .appHidden && !canvas.isRunning)
    let drawn = canvas.drawn, advances = stage.advances
    now = await beat(canvas, 20, from: now)
    #expect(canvas.drawn == drawn && stage.advances == advances)
    canvas.sight = { nil }
    canvas.wake()
    #expect(canvas.isRunning)
    // Reduce Motion: the pose is drawn, and then the clock stops for want of anything to draw.
    var still = someDay
    still.reduceMotion = true
    stage.dayChanged(from: someDay, to: still)
    now = await beat(canvas, 30, from: now + 1)
    #expect(canvas.rest == .still && !canvas.isRunning)
    let resting = canvas.drawn
    now = await beat(canvas, 30, from: now)
    #expect(canvas.drawn == resting)
    // A glass wakes it for the few frames the new level takes.
    var more = still
    more.millilitres = 3_600
    stage.dayChanged(from: still, to: more)
    #expect(canvas.isRunning)
    now = await beat(canvas, 30, from: now)
    #expect(canvas.drawn > resting && canvas.drawn <= resting + 3)
    #expect(canvas.rest == .still && !canvas.isRunning)
    canvas.close()
}

@available(macOS 15, *)
@MainActor @Test func theCanvasDrawsAtTheWindowsOwnScaleInTheLayersColoursAndFollowsItsSize() async throws {
    let stage = MacJugStage()
    // A window that is never put on screen.
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 440), styleMask: .borderless,
                          backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let canvas = MacJugCanvasView(stage: stage)
    canvas.setFrameSize(NSSize(width: 176, height: 196))
    window.contentView?.addSubview(canvas)
    let scale = window.backingScaleFactor
    #expect(canvas.drawableSize == CGSize(width: (176 * scale).rounded(), height: (196 * scale).rounded()))
    #expect(canvas.layer is CAMetalLayer)
    #expect(canvas.layer?.contentsScale == scale)
    // sRGB-coded bytes shown as Display P3, see-through: the iPhone's layer.
    #expect(canvas.pixelFormat == .bgra8Unorm_srgb)
    #expect(canvas.colourSpace?.name == CGColorSpace.displayP3)
    #expect(canvas.layer?.isOpaque == false)
    // The popup's size.
    let popup = MacJugView.Layout(height: 170).view
    canvas.setFrameSize(popup)
    #expect(canvas.drawableSize == CGSize(width: (popup.width * scale).rounded(), height: (popup.height * scale).rounded()))
    // A click goes through the picture to the view around it.
    #expect(canvas.hitTest(NSPoint(x: 20, y: 20)) == nil)
    canvas.removeFromSuperview()
    canvas.close()
}

// MARK: Low Power Mode

@MainActor @Test func lowPowerModeOrAHotMacAsksTheJugToSave() async throws {
    let centre = NotificationCenter()
    final class Report: @unchecked Sendable { var reading = MacJugPower.Reading() }
    let report = Report()
    let power = MacJugPower(centre: centre, read: { report.reading })
    #expect(!power.isSaving)
    func settle(_ wanted: Bool) async {
        for _ in 0..<200 where power.isSaving != wanted { try? await Task.sleep(for: .milliseconds(5)) }
    }
    report.reading.lowPowerMode = true
    // Not before the Mac says so.
    #expect(!power.isSaving)
    centre.post(name: .NSProcessInfoPowerStateDidChange, object: nil)
    await settle(true)
    #expect(power.isSaving)
    report.reading.lowPowerMode = false
    centre.post(name: .NSProcessInfoPowerStateDidChange, object: nil)
    await settle(false)
    #expect(!power.isSaving)
    // Heat: fair and nominal are fine, serious and critical are not.
    for (state, saves) in [(ProcessInfo.ThermalState.fair, false), (.serious, true), (.nominal, false), (.critical, true)] {
        report.reading.thermalState = state
        centre.post(name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        await settle(saves)
        #expect(power.isSaving == saves, "\(state.rawValue)")
    }
    // A reading that asks to save at the start is taken at once.
    #expect(MacJugPower(centre: centre, read: { MacJugPower.Reading(lowPowerMode: true) }).isSaving)
    #expect(MacJugPower.Reading(thermalState: .serious).asksToSave && !MacJugPower.Reading().asksToSave)
}

// MARK: The view

/// A view as an in-process render finds it, in a window that is never put on screen.
@MainActor private func rendered(_ view: some View) async throws -> (size: CGSize, bitmap: NSBitmapImageRep) {
    let host = NSHostingView(rootView: view)
    let size = host.fittingSize
    let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer { window.close() }
    try await Task.sleep(for: .milliseconds(100))
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    return (size, bitmap)
}

@MainActor @Test func theViewTakesItsSlotAndShowsTheStandInUntilTheLiveJugHasBeenShown() async throws {
    struct Surface<Jug: View>: View {
        var dark: Bool
        @ViewBuilder var jug: Jug
        var body: some View {
            jug.padding(40)
                .background(dark ? Color(red: 0x10 / 255.0, green: 0x1B / 255.0, blue: 0x34 / 255.0)
                    : Color(red: 0xF8 / 255.0, green: 0xF9 / 255.0, blue: 0xFC / 255.0))
                .environment(\.colorScheme, dark ? .dark : .light)
                .environment(\.trackerPopupVisible, true)
                .environment(\.trackerReduceMotionOverride, true)
        }
    }
    for dark in [false, true] {
        // The window is never put on screen, so the live jug has not been shown in it: what an
        // in-process render finds in the slot is the stand-in.
        let jug = try await rendered(Surface(dark: dark) { MacJugView(millilitres: 2_250, goal: 4_000) })
        // The slot is the layout's, whatever is drawn in it. (AppKit rounds what a hosted view asks
        // for to whole pixels.)
        let slot = MacJugView.Layout(height: 170).slot
        #expect(abs(jug.size.width - (slot.width + 80)) < 1 && abs(jug.size.height - 250) < 1)
        // The still at five eighths: water in the belly, none in the neck above it. Water is a far
        // stronger blue than the empty glass over either ground (blue less red is 150 of 255 and
        // more; the glass comes to 85 on the light ground and 126 on the dark one).
        func blue(_ x: CGFloat, _ y: CGFloat) -> Bool {
            guard let colour = jug.bitmap.colorAt(x: Int(x * CGFloat(jug.bitmap.pixelsWide)), y: Int(y * CGFloat(jug.bitmap.pixelsHigh)))?
                .usingColorSpace(.sRGB) else { return false }
            return (colour.blueComponent - colour.redComponent) * 255 >= 150
        }
        #expect(blue(0.47, 0.56), "no water where the stand-in's belly is, dark \(dark)")
        #expect(!blue(0.47, 0.34), "water in the stand-in's neck, dark \(dark)")
        #expect(!blue(0.06, 0.06))
        // macOS 14 cannot draw the live jug and shows `MacJugStandIn` in its place: the same slot
        // and, pixel for pixel, the picture a loading jug shows.
        let standIn = try await rendered(Surface(dark: dark) { MacJugStandIn(millilitres: 2_250, goal: 4_000) })
        #expect(standIn.size == jug.size)
        #expect(standIn.bitmap.representation(using: .png, properties: [:]) == jug.bitmap.representation(using: .png, properties: [:]),
                "the stand-in is not the picture a loading jug shows, dark \(dark)")
        // Another day's water, another picture.
        let empty = try await rendered(Surface(dark: dark) { MacJugStandIn(millilitres: 0, goal: 4_000) })
        #expect(empty.bitmap.representation(using: .png, properties: [:]) != standIn.bitmap.representation(using: .png, properties: [:]))
    }
}
