import OSLog
import RealityKit
import simd
import SwiftUI

/// The water jug as a 3D character: it idles, glances about and blinks, its water follows the day's
/// total, it bounces for a glass, cheers for the goal and waves when tapped.
///
/// It can be any size (`height`), and a screen can direct it: `cue` starts a move, `expression` sets
/// its face, `lookAt` turns its eyes, `wavesOnTap` and `reactsToWater` switch off what it does by
/// itself. A still picture of the jug at the same water level (`JugFill0` … `JugFill8`) shows while
/// the model loads and stays if it cannot load, so the slot is never empty. `JugDirector` decides
/// the pose; this view only draws it.
struct JugCharacterView: View {
    let millilitres: Int
    /// The day's water goal: a full jug.
    var goal = 4_000
    /// The height of the jug's slot in points. The width, the drawn area around it, the floor shadow
    /// and the stand-in all follow from it (`Layout`). The model is drawn at the screen's own scale,
    /// so it is sharp at any size.
    var height: CGFloat = JugCharacterView.slot.height
    /// A move asked for from outside: hand over a new `JugCue` to start one (the same move again is
    /// a new cue too). A cue that is already there when the jug appears plays once the model has
    /// loaded. With Reduce Motion the jug stands still and no cue plays.
    var cue: JugCue?
    /// What the face wears while no move brings an expression of its own.
    var expression = JugExpression.open
    /// A point for the eyes to look at, in this view's own coordinates (points from the top left of
    /// the slot; it may lie outside the slot). Nil: the jug glances about by itself.
    var lookAt: CGPoint?
    /// A tap makes the jug wave.
    var wavesOnTap = true
    /// More water makes the jug bounce, and the glass that reaches the goal makes it cheer. Without
    /// it only the level follows.
    var reactsToWater = true
    @Environment(\.trackerReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.trackerPopupVisible) private var visible
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var stage = JugStage()
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }

    /// The room the jug takes in the layout at its standard size. It is drawn in a larger area
    /// (`JugStage.viewSize`) that overhangs the top and the sides, so a jump or a lean is not cut off
    /// and does not push the rows around it.
    nonisolated static let slot = CGSize(width: 128, height: 140)

    /// Where everything goes for a slot of one height. All of it is the standard size's layout
    /// (`slot`, `JugStage`) times `scale`.
    struct Layout: Equatable, Sendable {
        let scale: CGFloat
        /// The room the jug takes in the layout.
        var slot: CGSize { CGSize(width: JugCharacterView.slot.width * scale, height: JugCharacterView.slot.height * scale) }
        /// The area the model is drawn in: bottom edge and middle on the slot's, with room above for
        /// a jump and at the sides for a lean.
        var view: CGSize { CGSize(width: JugStage.viewSize.width * scale, height: JugStage.viewSize.height * scale) }
        /// The still picture: as wide as the slot, taller than it (the stills keep a jump's headroom).
        var still: CGSize { CGSize(width: Still.size.width * scale, height: Still.size.height * scale) }
        /// How far the still's bottom edge sits above the slot's.
        var stillLift: CGFloat { Still.lift * scale }
        var shadow: CGSize { CGSize(width: JugStage.shadowWidth * scale, height: 7 * scale) }
        var shadowBlur: CGFloat { 3.5 * scale }
        /// The shadow's centre from the slot's bottom middle: left, and up to the floor line.
        var shadowOffset: CGSize {
            CGSize(width: -JugStage.centreOffset * scale, height: (3.5 - JugStage.floorInset) * scale)
        }
        /// The middle between the jug's eyes, from the slot's top left.
        var eyes: CGPoint { CGPoint(x: 41 * scale, y: 51 * scale) }

        init(height: CGFloat) {
            scale = max(height, 1) / JugCharacterView.slot.height
        }
    }

    /// The still pictures of the standing jug (`iOS/Shared/Brand.xcassets`, from
    /// design/brand-art). They were drawn from this stage: 128 points wide of its 176, from 29.87
    /// points below its top edge to 0.8 above its bottom edge, so a still laid out by `Layout`
    /// covers the live model exactly.
    enum Still {
        nonisolated static let size = CGSize(width: 128, height: 1_240 / 7.5)
        nonisolated static let lift: CGFloat = 0.8

        /// The picture for a water level, in eighths of the day's goal: `JugFill0` only with no water
        /// at all and `JugFill8` only once the goal is reached.
        nonisolated static func name(millilitres: Int, goal: Int) -> String {
            guard millilitres > 0, goal > 0 else { return "JugFill0" }
            guard millilitres < goal else { return "JugFill8" }
            let eighths = (Double(millilitres) / Double(goal) * 8).rounded()
            return "JugFill\(min(7, max(1, Int(eighths))))"
        }
    }

    var body: some View {
        let stage = self.stage
        let layout = Layout(height: height)
        ZStack(alignment: .bottom) {
            // A soft shadow where the boots stand; neither the 3D view nor the still has a floor to
            // cast one on. It thins out and spreads as the jug leaves the floor.
            let lift = stage.lift
            Ellipse().fill(colorScheme == .dark ? Color.black.opacity(0.34) : Brand.Palette.cobalt.opacity(0.18))
                .frame(width: layout.shadow.width, height: layout.shadow.height)
                .scaleEffect(1 + 0.25 * lift)
                .opacity(1 - 0.45 * lift)
                .blur(radius: layout.shadowBlur * (1 + lift))
                .offset(layout.shadowOffset)
            if stage.phase != .failed {
                RealityView { content in
                    content.camera = .virtual
                    // Plain, sharp drawing in the app's own colours: no lens effects, no extended range.
                    content.renderingEffects.antialiasing = .multisample4X
                    content.renderingEffects.motionBlur = .disabled
                    content.renderingEffects.depthOfField = .disabled
                    content.renderingEffects.cameraGrain = .disabled
                    content.renderingEffects.dynamicRange = .standard
                    guard let jug = await stage.load() else { return }
                    content.add(jug)
                    // The stage keeps this subscription, so the subscription must not keep the stage.
                    // (Written out as `stage = stage`: the short form draws a compiler warning here.)
                    stage.updates = content.subscribe(to: SceneEvents.Update.self) { [weak stage = stage] event in
                        let seconds = event.deltaTime
                        MainActor.assumeIsolated { stage?.tick(seconds) }
                    }
                }
                .frame(width: layout.view.width, height: layout.view.height)
                // The model is there at once; the still fades away over it, so the jug never thins out.
                .opacity(stage.phase == .ready ? 1 : 0)
                .animation(nil, value: stage.phase)
                .allowsHitTesting(false)
            }
            if !stage.hasDrawn {
                Image(Still.name(millilitres: millilitres, goal: goal))
                    .resizable().interpolation(.high)
                    .frame(width: layout.still.width, height: layout.still.height)
                    .offset(y: -layout.stillLift)
                    .transition(.opacity)
            }
        }
        .frame(width: layout.slot.width, height: layout.slot.height, alignment: .bottom)
        .animation(.easeOut(duration: 0.18), value: stage.hasDrawn)
        .contentShape(Rectangle())
        .gesture(TapGesture().onEnded { stage.tapped() }, isEnabled: wavesOnTap)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(goal == 4_000 ? "Four-litre water jug" : "Water jug")
        .accessibilityValue("\(millilitres) of \(goal.formatted()) millilitres\(millilitres > goal ? ", goal exceeded" : "")")
        .onChange(of: JugStage.Day(millilitres: millilitres, goal: goal, reduceMotion: reduceMotion, visible: visible,
                                   dark: colorScheme == .dark, reactsToWater: reactsToWater),
                  initial: true) { old, new in
            stage.dayChanged(from: old, to: new)
        }
        .onChange(of: cue, initial: true) { _, cue in
            if let cue { stage.play(cue) }
        }
        .onChange(of: expression, initial: true) { _, expression in stage.wear(expression) }
        .onChange(of: gaze(in: layout), initial: true) { _, gaze in stage.look(gaze) }
    }

    /// The direction from the eyes to `lookAt`, as the director takes it.
    private func gaze(in layout: Layout) -> SIMD2<Float>? {
        lookAt.map { Self.gaze(toward: $0, in: layout) }
    }

    /// How far the eyes turn for a point: in proportion to its distance from them, up to
    /// `farthestLook` of the way to the edge of the eye for a point a slot's height away or more
    /// (at the very edge the pupils all but leave the eye).
    nonisolated static func gaze(toward point: CGPoint, in layout: Layout) -> SIMD2<Float> {
        let reach = layout.slot.height
        var direction = SIMD2(Float((point.x - layout.eyes.x) / reach), Float((layout.eyes.y - point.y) / reach))
        let length = (direction * direction).sum().squareRoot()
        if length > 1 { direction /= length }
        return direction * farthestLook
    }

    nonisolated static let farthestLook: Float = 0.8
}

/// Owns the loaded model and puts the director's pose on it once per drawn frame.
@MainActor @Observable
final class JugStage {
    enum Phase { case loading, ready, failed }

    /// What Today tells the jug.
    struct Day: Equatable {
        var millilitres: Int
        var goal: Int
        var reduceMotion: Bool
        /// False while the app is not on screen: the jug holds its pose.
        var visible: Bool
        /// The ground behind the jug is dark: the glass is tinted to show against it.
        var dark = false
        /// More water is worth a bounce or a cheer; without it only the level follows.
        var reactsToWater = true
    }

    /// How much of what the moves name the model actually has. Anything missing fails the load.
    struct Fit: Equatable {
        /// Joints of the moves found in the model's skeleton, and the names of those that were not.
        var joints = 0
        var missingJoints: [String] = []
        /// Water blend shapes found on the model, and the names of those that were not.
        var waterShapes = 0
        var missingWaterShapes: [String] = []
        /// Parts of the model the look below is put on by name, and are not there.
        var missingParts: [String] = []
    }

    // MARK: Framing. One number sets the jug's size; the camera follows from it.

    /// The drawn area in points: the jug's slot, plus room above for a jump and at the sides for a lean.
    nonisolated static let viewSize = CGSize(width: 176, height: 196)
    /// Metres of the model shown per point. The jug is about 0.18 m wide and 0.19 m tall.
    private nonisolated static let metresPerPoint: Float = 0.0016
    /// How far above the bottom edge the floor under the boots sits, in points.
    nonisolated static let floorInset: CGFloat = 9
    /// The middle between the drop at the spout and the handle, in metres from the jug's own centre.
    private nonisolated static let centreX: Float = 0.0085
    /// The same in points: how far left of the view's middle the jug's own centre is drawn.
    nonisolated static var centreOffset: CGFloat { CGFloat(centreX / metresPerPoint) }
    nonisolated static var shadowWidth: CGFloat { CGFloat(0.088 / metresPerPoint) }
    /// A long lens, close to the flat view of the artwork.
    private static let fieldOfView: Float = 20

    // MARK: Look. What the phone's renderer needs to draw the model like the artwork (the model file
    // carries the materials of the Blender scene; see docs/jug-character.md).

    private static let keyLightIntensity: Float = 2_600
    /// The studio light's brightness, as a power of two.
    private static let studioExponent: Float = 0.4
    private static let cobalt = UIColor(red: 0.07, green: 0.24, blue: 0.94, alpha: 1)
    /// The glass is one see-through layer in front of the water, so its tint decides both how the empty
    /// part reads against the ground and how much of the water's colour is left. On Ink a pale tint
    /// read as grey, so the dark glass is blue too, and lighter than the water.
    private struct Glass {
        var tint: UIColor
        var opacity: Float
    }
    private static let glassOnLight = Glass(tint: UIColor(red: 0.15, green: 0.40, blue: 0.98, alpha: 1), opacity: 0.30)
    private static let glassOnDark = Glass(tint: UIColor(red: 0.33, green: 0.55, blue: 1.00, alpha: 1), opacity: 0.16)
    private static let waterGlow: Float = 0.3
    /// The joint that lifts the whole jug in a jump, and the height (metres) at which the floor shadow
    /// is at its faintest: about the plain jump's.
    private static let carrierJoint = "cog"
    private static let liftRange: Float = 0.05
    private static let glassPart = "Jug_Glass", waterPart = "Jug_Water", solidParts = ["Jug_Handle", "Jug_Drop"]
    /// The model keeps a puddle at the lowest level, to cover the tops of the legs inside the glass. Below
    /// this level (0...1 of the glass) the water thins out, so a day without water shows an empty jug.
    private static let puddleFade: Float = 0.01

    private(set) var phase = Phase.loading
    // Loading the USD and showing its pixels are separate steps. Keep the still over RealityView
    // until it has had a frame to render, including in a held pose or with Reduce Motion.
    private(set) var hasDrawn = false
    @ObservationIgnored private var receivedUpdate = false
    /// How far off the floor the jug is, 0 (standing) ... 1 (a jump's height or more), in steps:
    /// what the floor shadow follows.
    private(set) var lift: CGFloat = 0
    /// Set by `load()`, also when the load fails for an incomplete fit.
    @ObservationIgnored private(set) var fit: Fit?
    /// Keeps the per-frame subscription alive for as long as the view shows.
    @ObservationIgnored var updates: EventSubscription?
    @ObservationIgnored private var day = Day(millilitres: 0, goal: 4_000, reduceMotion: false, visible: true)
    @ObservationIgnored private var director: JugDirector?
    /// What was asked from outside, kept for a model that is still loading.
    @ObservationIgnored private var cue: JugCue?
    @ObservationIgnored private var mood = JugExpression.open
    @ObservationIgnored private var gaze: SIMD2<Float>?
    /// The joint that carries the whole jug, and how high it stands at rest (metres).
    @ObservationIgnored private var carrier: (joint: Int, rest: Float)?
    @ObservationIgnored private var skins: [Skin] = []
    @ObservationIgnored private var water: Water?
    @ObservationIgnored private var glass: [(entity: Entity, material: Int)] = []
    @ObservationIgnored private var waterSurface: [(entity: Entity, material: Int)] = []
    @ObservationIgnored private var waterOpacity: Float?
    /// A capture asked for one moment of a move: time stands still.
    @ObservationIgnored private var held = false
    @ObservationIgnored private var shown: JugDirector.Frame?
    private static let log = Logger(subsystem: "app.daily-challenge.ios", category: "jug")

    private enum LoadFailure: Error {
        case filesMissing, noIdleMove, noSkeleton
        case jointsMissing([String]), waterShapesMissing([String]), partsMissing([String])
    }

    /// A part of the model that bends with the skeleton, reached through whichever of the two joint
    /// interfaces it arrived with.
    private struct Skin {
        enum Reach {
            case model(ModelEntity)
            case poses(Entity)
        }
        let reach: Reach
        /// The joints as loaded, and for each the matching joint of the moves (nil: left as loaded).
        let loaded: [Transform]
        let source: [Int?]
    }

    private struct Water {
        let entity: Entity
        /// For each weight of the model's blend shape, its place in `JugWaterShapes.shapes`.
        let source: [Int?]
    }

    // MARK: Loading

    /// Loads the model and its moves, and returns everything to put in the view. Nil when a file is
    /// missing or is not what the code expects, the still picture stays.
    func load() async -> Entity? {
        hasDrawn = false
        receivedUpdate = false
        skins = []
        water = nil
        glass = []
        waterSurface = []
        waterOpacity = nil
        shown = nil
        held = false
        fit = nil
        carrier = nil
        let started = ContinuousClock.now
        #if DEBUG
        // `-jug-still` on a fixture launch: the model is not loaded, so the still picture stays, as it
        // does when the model cannot load.
        if PhoneFixtures.isFixtureLaunch, ProcessInfo.processInfo.arguments.contains("-jug-still") {
            phase = .failed
            return nil
        }
        #endif
        do {
            guard let modelFile = Bundle.main.url(forResource: "Jug", withExtension: "usdz"),
                  let movesFile = Bundle.main.url(forResource: "JugClips", withExtension: "bin") else {
                throw LoadFailure.filesMissing
            }
            let library = try JugClipLibrary(data: Data(contentsOf: movesFile))
            let progress = JugDirector.progress(millilitres: day.millilitres, goal: day.goal)
            guard var director = JugDirector(library: library, progress: progress) else {
                throw LoadFailure.noIdleMove
            }
            let jug = try await Entity(contentsOf: modelFile)
            var fit = bind(jug, to: library)
            fit.missingParts = dress(jug)
            self.fit = fit
            guard !skins.isEmpty else { throw LoadFailure.noSkeleton }
            // A jug that moves only in part, whose level stands still or whose glass hides the water is
            // worse than the still picture.
            guard fit.missingJoints.isEmpty else { throw LoadFailure.jointsMissing(fit.missingJoints) }
            guard fit.missingWaterShapes.isEmpty else { throw LoadFailure.waterShapesMissing(fit.missingWaterShapes) }
            guard fit.missingParts.isEmpty else { throw LoadFailure.partsMissing(fit.missingParts) }

            // The day may have changed while the model loaded, and a screen may have asked for a face,
            // a look or a move already.
            director.reduceMotion = day.reduceMotion
            director.setProgress(JugDirector.progress(millilitres: day.millilitres, goal: day.goal), animated: false)
            director.mood = mood.rawValue
            director.gaze = gaze
            if let cue { director.play(cue.move.rawValue, then: cue.then?.rawValue) }
            carrier = library.jointNames.firstIndex(of: Self.carrierJoint).map { ($0, library.rest[$0].translation.y) }
            #if DEBUG
            // `-jug-pose` on a fixture launch: one moment of a move, the same on every run.
            if let pose = PhoneFixtures.jugPose {
                director.play(pose.move)
                var left = pose.seconds
                while left > 0 {
                    _ = director.advance(by: min(left, 1.0 / 60))
                    left -= 1.0 / 60
                }
                // No time passes in a held pose, so the face and the eyes are where they were asked to be.
                director.settleFace()
                held = true
            }
            #endif
            let first = director.advance(by: 0)
            self.director = director
            apply(first, fill: director.fill)

            let root = Entity()
            root.addChild(jug)
            root.addChild(Self.camera())
            root.addChild(Self.keyLight())
            if let studio = Self.studio() {
                root.addChild(studio)
                var waiting = [jug]
                while let entity = waiting.popLast() {
                    waiting.append(contentsOf: entity.children)
                    entity.components.set(ImageBasedLightReceiverComponent(imageBasedLight: studio))
                }
            } else {
                Self.log.notice("The jug's studio light could not be made; it is lit by the default light.")
            }
            phase = .ready
            Self.log.debug("The 3D jug is ready after \(String(describing: ContinuousClock.now - started), privacy: .public).")
            return root
        } catch {
            Self.log.error("The 3D jug could not be loaded: \(String(describing: error), privacy: .public)")
            phase = .failed
            return nil
        }
    }

    private func bind(_ jug: Entity, to library: JugClipLibrary) -> Fit {
        var joints: [String: Int] = [:]
        for (index, name) in library.jointNames.enumerated() { joints[name] = index }
        // The model names a joint by its path from the root ("root/cog/spin"); the moves by its own name.
        func sources(_ names: [String]) -> [Int?] {
            names.map { joints[String($0.split(separator: "/").last ?? "")] }
        }
        var waiting = [jug]
        while let entity = waiting.popLast() {
            waiting.append(contentsOf: entity.children)
            if let model = entity as? ModelEntity, !model.jointNames.isEmpty {
                skins.append(Skin(reach: .model(model), loaded: model.jointTransforms, source: sources(model.jointNames)))
            } else if let pose = entity.components[SkeletalPosesComponent.self]?.poses.default {
                let all = pose.jointTransforms
                skins.append(Skin(reach: .poses(entity), loaded: (all.startIndex..<all.endIndex).map { all[$0] },
                                  source: sources(pose.jointNames)))
            }
            if water == nil { water = Self.water(on: entity, shapes: library.water.shapes) }
        }
        let found = Set(skins.flatMap { $0.source.compactMap { $0 } })
        let shapes = Set(water?.source.compactMap { $0 } ?? [])
        return Fit(joints: found.count,
                   missingJoints: library.jointNames.indices.filter { !found.contains($0) }.map { library.jointNames[$0] },
                   waterShapes: shapes.count,
                   missingWaterShapes: library.water.shapes.indices.filter { !shapes.contains($0) }
                       .map { library.water.shapes[$0] })
    }

    private static func water(on entity: Entity, shapes: [String]) -> Water? {
        if entity.components[BlendShapeWeightsComponent.self] == nil, let model = entity.components[ModelComponent.self] {
            // A model from a file can arrive without the component; it is made from the mesh.
            let made = BlendShapeWeightsComponent(weightsMapping: BlendShapeWeightsMapping(meshResource: model.mesh))
            guard !made.weightSet.isEmpty else { return nil }
            entity.components.set(made)
        }
        guard let names = entity.components[BlendShapeWeightsComponent.self]?.weightSet.default?.weightNames else {
            return nil
        }
        let source = names.map { name in shapes.firstIndex { name == $0 || name.hasSuffix($0) } }
        return source.contains { $0 != nil } ? Water(entity: entity, source: source) : nil
    }

    /// Gives the model's surfaces the look above. A part is found by the name the model file gave it;
    /// returns the names that were not found.
    private func dress(_ jug: Entity) -> [String] {
        var found: Set<String> = []
        var waiting = [jug]
        while let entity = waiting.popLast() {
            waiting.append(contentsOf: entity.children)
            guard var model = entity.components[ModelComponent.self] else { continue }
            var materialOf: [String: Int] = [:]
            for part in model.mesh.contents.models.flatMap(\.parts) where part.materialIndex < model.materials.count {
                materialOf[part.id] = part.materialIndex
            }
            for part in Self.solidParts {
                guard let index = materialOf[part], var solid = model.materials[index] as? PhysicallyBasedMaterial else { continue }
                solid.baseColor = .init(tint: Self.cobalt)
                solid.emissiveColor = .init(color: Self.cobalt)
                solid.emissiveIntensity = 0.2
                model.materials[index] = solid
                found.insert(part)
            }
            entity.components.set(model)
            if let index = materialOf[Self.glassPart], model.materials[index] is PhysicallyBasedMaterial {
                glass.append((entity, index))
                found.insert(Self.glassPart)
            }
            if let index = materialOf[Self.waterPart] {
                waterSurface.append((entity, index))
                found.insert(Self.waterPart)
            }
        }
        tintGlass()
        showWater(1)
        return ([Self.glassPart, Self.waterPart] + Self.solidParts).filter { !found.contains($0) }
    }

    /// The glass for the ground behind it: blue on the light one, a lighter blue on the dark one.
    private func tintGlass() {
        let look = day.dark ? Self.glassOnDark : Self.glassOnLight
        for (entity, index) in glass {
            guard var model = entity.components[ModelComponent.self], index < model.materials.count,
                  var material = model.materials[index] as? PhysicallyBasedMaterial else { continue }
            material.baseColor = .init(tint: look.tint)
            material.blending = .transparent(opacity: .init(floatLiteral: look.opacity))
            // Soft and dull: a see-through surface keeps its whole shine, which would white the glass out.
            material.roughness = 0.5
            material.specular = 0.2
            // Only the faces turned to the viewer: one layer of glass over the water, two over the empty part.
            material.faceCulling = .back
            material.writesDepth = false
            model.materials[index] = material
            entity.components.set(model)
        }
    }

    /// Draws the water solid (1), thinned, or not at all (0).
    private func showWater(_ opacity: Float) {
        guard opacity != waterOpacity else { return }
        waterOpacity = opacity
        for (entity, index) in waterSurface {
            guard var model = entity.components[ModelComponent.self], index < model.materials.count else { continue }
            if opacity <= 0 {
                // A see-through surface still shines; nothing at all has to be a material without light.
                var nothing = UnlitMaterial(color: .clear)
                nothing.blending = .transparent(opacity: .init(floatLiteral: 0))
                nothing.writesDepth = false
                model.materials[index] = nothing
            } else {
                var water = PhysicallyBasedMaterial()
                water.baseColor = .init(tint: Self.cobalt)
                water.emissiveColor = .init(color: Self.cobalt)
                water.emissiveIntensity = Self.waterGlow * opacity
                water.roughness = 0.5
                water.specular = .init(floatLiteral: 0.5 * opacity)
                water.blending = opacity >= 1 ? .opaque : .transparent(opacity: .init(floatLiteral: opacity))
                model.materials[index] = water
            }
            entity.components.set(model)
        }
    }

    private static func camera() -> Entity {
        let height = Float(viewSize.height) * metresPerPoint
        let centre = SIMD3<Float>(centreX, height / 2 - Float(floorInset) * metresPerPoint, 0)
        let distance = height / 2 / tan(fieldOfView / 2 * .pi / 180)
        let camera = Entity()
        camera.components.set(PerspectiveCameraComponent(near: 0.05, far: 5, fieldOfViewInDegrees: fieldOfView))
        // From slightly above, as in the artwork.
        camera.look(at: centre, from: centre + SIMD3<Float>(0, 0.03, distance), relativeTo: nil)
        return camera
    }

    private static func keyLight() -> Entity {
        let light = Entity()
        light.components.set(DirectionalLightComponent(color: .white, intensity: keyLightIntensity))
        light.look(at: SIMD3<Float>(0, 0.1, 0), from: SIMD3<Float>(-0.5, 0.9, 1.0), relativeTo: nil)
        return light
    }

    /// Soft light from all round, brighter from above: a studio in one small picture. Without it the
    /// jug would be lit by RealityKit's default surroundings, which the app does not control.
    private static func studio() -> Entity? {
        let width = 256, height = 128
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let greys: [CGFloat] = [1.0, 0.8, 0.5]
        let colours = greys.map { CGColor(srgbRed: $0, green: $0, blue: $0, alpha: 1) } as CFArray
        guard let gradient = CGGradient(colorsSpace: space, colors: colours, locations: [0, 0.5, 1]) else { return nil }
        // Core Graphics draws from the bottom up: the sky is the top row of the picture.
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: height), end: .zero, options: [])
        guard let image = context.makeImage(),
              let environment = try? EnvironmentResource(equirectangular: image, withName: "JugStudio") else { return nil }
        let studio = Entity()
        studio.components.set(ImageBasedLightComponent(source: .single(environment),
                                                       intensityExponent: studioExponent))
        return studio
    }

    // MARK: Running

    func dayChanged(from old: Day, to new: Day) {
        day = new
        if new.dark != old.dark { tintGlass() }
        guard var director else { return }
        director.reduceMotion = new.reduceMotion
        if held {
            director.setProgress(JugDirector.progress(millilitres: new.millilitres, goal: new.goal), animated: false)
            apply(director.advance(by: 0), fill: director.fill)
        } else if new.goal != old.goal {
            director.setProgress(JugDirector.progress(millilitres: new.millilitres, goal: new.goal))
        } else if new.millilitres != old.millilitres {
            if new.reactsToWater {
                director.waterChanged(from: old.millilitres, to: new.millilitres, goal: new.goal)
            } else {
                director.setProgress(JugDirector.progress(millilitres: new.millilitres, goal: new.goal))
            }
        }
        self.director = director
    }

    func tapped() {
        director?.play(JugDirector.tapMove)
    }

    /// The body move playing now; nil until the model has loaded.
    var currentMove: String? { director?.currentMove }

    /// Starts a move asked for from outside (`JugCharacterView.cue`). A held capture pose stays.
    func play(_ cue: JugCue) {
        self.cue = cue
        guard !held else { return }
        director?.play(cue.move.rawValue, then: cue.then?.rawValue)
    }

    /// Sets the expression worn while no move brings its own.
    func wear(_ expression: JugExpression) {
        mood = expression
        change { $0.mood = expression.rawValue }
    }

    /// Turns the eyes: x toward the viewer's right, y up, each -1...1. Nil lets them glance about.
    func look(_ direction: SIMD2<Float>?) {
        gaze = direction
        change { $0.gaze = direction }
    }

    private func change(_ change: (inout JugDirector) -> Void) {
        guard var director else { return }
        change(&director)
        // No time passes in a held capture pose: the change is there at once, and is drawn now.
        if held {
            director.settleFace()
            apply(director.advance(by: 0), fill: director.fill)
        }
        self.director = director
    }

    /// One drawn frame has passed.
    func tick(_ seconds: TimeInterval) {
        guard phase == .ready else { return }
        if !hasDrawn {
            hasDrawn = receivedUpdate
            receivedUpdate = true
        }
        guard day.visible, !held, var director else { return }
        let frame = director.advance(by: Float(seconds))
        self.director = director
        apply(frame, fill: director.fill)
    }

    private func apply(_ frame: JugDirector.Frame, fill: Float) {
        guard frame != shown else { return }
        shown = frame
        if let carrier {
            // In tenths, so the view is asked to draw the shadow again only when it would look different.
            let height = (frame.joints[carrier.joint].translation.y - carrier.rest) / Self.liftRange
            let steps = CGFloat((min(1, max(0, height)) * 10).rounded() / 10)
            if steps != lift { lift = steps }
        }
        showWater(min(1, max(0, fill / Self.puddleFade)))
        for skin in skins {
            var transforms = skin.loaded
            for (index, source) in skin.source.enumerated() where index < transforms.count {
                if let source { transforms[index] = Transform(frame.joints[source]) }
            }
            switch skin.reach {
            case .model(let model):
                model.jointTransforms = transforms
            case .poses(let entity):
                guard var component = entity.components[SkeletalPosesComponent.self],
                      var pose = component.poses.default else { continue }
                pose.jointTransforms = JointTransforms(transforms)
                component.poses.default = pose
                entity.components.set(component)
            }
        }
        if let water, var component = water.entity.components[BlendShapeWeightsComponent.self],
           var shape = component.weightSet.default {
            for (index, source) in water.source.enumerated() where index < shape.weights.endIndex {
                if let source, source < frame.water.count { shape.weights[index] = frame.water[source] }
            }
            component.weightSet.default = shape
            water.entity.components.set(component)
        }
    }
}

private extension Transform {
    init(_ joint: JugTransform) {
        self.init(scale: joint.scale,
                  rotation: simd_quatf(ix: joint.rotation.x, iy: joint.rotation.y, iz: joint.rotation.z,
                                       r: joint.rotation.w),
                  translation: joint.translation)
    }
}
