import Foundation
import RealityKit
import simd
import Testing
import UIKit
@testable import Daily_Challenge

// The model the app ships, loaded inside the app by the same code as Today (`JugStage.load()`): a
// model file that no longer fits the moves, or a renderer that reads it differently, fails here
// rather than quietly leaving the flat jug on screen. The moves and the director have their own
// tests in JugCharacterTests, which need no RealityKit.

private let emptyDay = JugStage.Day(millilitres: 0, goal: 4_000, reduceMotion: false, visible: true)

@MainActor private func skinned(in root: Entity) -> ModelEntity? {
    var waiting = [root]
    while let entity = waiting.popLast() {
        if let model = entity as? ModelEntity, !model.jointNames.isEmpty { return model }
        waiting.append(contentsOf: entity.children)
    }
    return nil
}

@MainActor private func waterMaterial(of model: ModelEntity) throws -> any RealityKit.Material {
    let component = try #require(model.model)
    let part = try #require(component.mesh.contents.models.flatMap(\.parts).first { $0.id == "Jug_Water" })
    return component.materials[part.materialIndex]
}

@MainActor @Test func theBundledModelLoadsWithEveryJointWaterShapeAndPartTheAppNeeds() async throws {
    let stage = JugStage()
    let root = await stage.load()
    #expect(root != nil)
    #expect(stage.phase == .ready)
    let fit = try #require(stage.fit)
    #expect(fit.missingJoints == [])
    #expect(fit.joints == 50)
    #expect(fit.missingWaterShapes == [])
    #expect(fit.waterShapes == 12)
    #expect(fit.missingParts == [])
}

@MainActor @Test func theStillPoseOnTheModelIsTheDirectorsJointForJointAndShapeForShape() async throws {
    let file = try #require(Bundle.main.url(forResource: "JugClips", withExtension: "bin"))
    let moves = try JugClipLibrary(data: Data(contentsOf: file))
    // Reduce Motion and a full day: one pose, with nothing left to time.
    let stage = JugStage()
    stage.dayChanged(from: emptyDay, to: JugStage.Day(millilitres: 4_000, goal: 4_000, reduceMotion: true, visible: true))
    let root = try #require(await stage.load())
    let model = try #require(skinned(in: root))
    #expect(!stage.hasDrawn)
    stage.tick(1.0 / 60)
    #expect(!stage.hasDrawn)
    stage.tick(1.0 / 60)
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
    let shapes = try #require(model.components[BlendShapeWeightsComponent.self]?.weightSet.default)
    #expect(shapes.weightNames.count == 12)
    for (index, name) in shapes.weightNames.enumerated() {
        let source = try #require(moves.water.shapes.firstIndex(of: name), "\(name)")
        #expect(abs(shapes.weights[index] - want.water[source]) < 1e-5, "\(name)")
    }
    #expect(want.water.contains { $0 > 0.5 })
    #expect(try waterMaterial(of: model) is PhysicallyBasedMaterial)
}

@MainActor @Test func aTapMovesTheSkeletonAnEmptyDayDrawsNoWaterAndAHiddenAppHoldsThePose() async throws {
    let stage = JugStage()
    let root = try #require(await stage.load())
    let model = try #require(skinned(in: root))
    // Nothing drunk yet: the puddle the model keeps is not drawn.
    #expect(try waterMaterial(of: model) is UnlitMaterial)

    let standing = model.jointTransforms
    stage.tapped()
    for _ in 0..<45 { stage.tick(1.0 / 60) }
    #expect(model.jointTransforms != standing)

    let glass = JugStage.Day(millilitres: 450, goal: 4_000, reduceMotion: false, visible: true)
    stage.dayChanged(from: emptyDay, to: glass)
    for _ in 0..<120 { stage.tick(1.0 / 60) }
    #expect(try waterMaterial(of: model) is PhysicallyBasedMaterial)

    var hidden = glass
    hidden.visible = false
    stage.dayChanged(from: glass, to: hidden)
    let held = model.jointTransforms
    for _ in 0..<30 { stage.tick(1.0 / 60) }
    #expect(model.jointTransforms == held)
    stage.dayChanged(from: hidden, to: glass)
    for _ in 0..<30 { stage.tick(1.0 / 60) }
    #expect(model.jointTransforms != held)
}

@MainActor private func joint(_ name: String, of model: ModelEntity) throws -> Transform {
    let index = try #require(model.jointNames.firstIndex { $0.split(separator: "/").last.map(String.init) == name })
    return model.jointTransforms[index]
}

@MainActor @Test func aMoveAFaceAndALookAskedForFromOutsideReachTheModel() async throws {
    let file = try #require(Bundle.main.url(forResource: "JugClips", withExtension: "bin"))
    let moves = try JugClipLibrary(data: Data(contentsOf: file))
    let floor = try #require(moves.jointNames.firstIndex(of: "cog").map { moves.rest[$0].translation.y })
    // Asked for before the model is there, as a screen does when it appears: the jump waits for it.
    let stage = JugStage()
    stage.play(JugCue(.jump))
    stage.wear(.sleepy)
    let root = try #require(await stage.load())
    let model = try #require(skinned(in: root))
    #expect(stage.currentMove == "Jump")
    #expect(stage.lift == 0)
    var highest: Float = 0
    var lifted: CGFloat = 0
    for _ in 0..<60 {
        stage.tick(1.0 / 60)
        highest = max(highest, try joint("cog", of: model).translation.y)
        lifted = max(lifted, stage.lift)
    }
    #expect(highest - floor > 0.04)
    // The floor shadow is told how high the jug is, and that it has landed.
    #expect(lifted > 0.8)
    for _ in 0..<120 { stage.tick(1.0 / 60) }
    #expect(stage.currentMove == JugDirector.idle)
    #expect(stage.lift == 0)

    // The sleepy face asked for at the start is worn now that no move brings its own.
    var plain = try #require(JugDirector(library: moves, progress: 0))
    plain.reduceMotion = true
    let open = plain.advance(by: 0)
    let lid = try #require(moves.jointNames.firstIndex(of: "lid_up_2_L"))
    #expect(simd_distance(try joint("lid_up_2_L", of: model).rotation.vector, open.joints[lid].rotation) > 0.01)

    stage.look(SIMD2(1, 0))
    for _ in 0..<30 { stage.tick(1.0 / 60) }
    let aim = try joint("pupil_aim_L", of: model).rotation.vector
    #expect(abs(abs(simd_dot(aim, JugDirector.look(SIMD2(1, 0)))) - 1) < 1e-4)
}

@MainActor @Test func aJugToldNotToReactToWaterOnlyRaisesItsLevel() async throws {
    let quiet = JugStage.Day(millilitres: 0, goal: 4_000, reduceMotion: false, visible: true, reactsToWater: false)
    let stage = JugStage()
    stage.dayChanged(from: emptyDay, to: quiet)
    let root = try #require(await stage.load())
    let model = try #require(skinned(in: root))
    var full = quiet
    full.millilitres = 4_000
    stage.dayChanged(from: quiet, to: full)
    #expect(stage.currentMove == JugDirector.idle)
    for _ in 0..<120 { stage.tick(1.0 / 60) }
    #expect(try waterMaterial(of: model) is PhysicallyBasedMaterial)
    // Left to itself the same glass is worth a cheer.
    var lively = full
    lively.reactsToWater = true
    lively.millilitres = 3_000
    stage.dayChanged(from: full, to: lively)
    var again = lively
    again.millilitres = 4_000
    stage.dayChanged(from: lively, to: again)
    #expect(stage.currentMove == JugDirector.goalMove)
}

@MainActor @Test func everyStandInPictureIsInTheAppInTheShapeTheLayoutGivesIt() throws {
    let shape = JugCharacterView.Still.size.width / JugCharacterView.Still.size.height
    for level in 0...8 {
        let image = try #require(UIImage(named: "JugFill\(level)"), "JugFill\(level)")
        #expect(abs(image.size.width / image.size.height - shape) < 0.001, "JugFill\(level)")
    }
    for millilitres in stride(from: 0, through: 4_500, by: 50) {
        #expect(UIImage(named: JugCharacterView.Still.name(millilitres: millilitres, goal: 4_000)) != nil)
    }
}
