import AppKit
import OSLog
import RealityKit
import simd

// The Mac's port of `JugStage` (iOS/DailyChallenge/Jug/JugCharacterView.swift). The framing, the
// lights, the colours and every rule are the iPhone's; what is left out is the iPhone's alone: the
// wait for a scrolling screen and the fixture launch arguments. docs/jug-character.md describes
// both. Everything RealityKit needs here exists from macOS 15 on.

/// What can be taken away from the live jug to see that the still picture takes its place and
/// stays: by a test (`MacJugStage.injected`). A release build takes nothing away.
enum MacJugFault: String, CaseIterable, Sendable {
    /// The water's mesh cannot be made, though the model has loaded.
    case water
    /// The Mac gives the layer no Metal device to draw with.
    case layer
    /// RealityKit's renderer cannot be made.
    case renderer
    /// The layer hands out no picture to draw into.
    case drawable
    /// Drawing a frame throws.
    case frame
}

/// Framing. One number sets the jug's size; the camera follows from it. The iPhone's values
/// (`JugStage`); kept apart from the stage because the layout needs them on macOS 14 too.
enum MacJugFraming {
    /// The drawn area in points: the jug's slot, plus room above for a jump and at the sides for a lean.
    static let viewSize = CGSize(width: 176, height: 196)
    /// Metres of the model shown per point. The jug is about 0.18 m wide and 0.19 m tall.
    static let metresPerPoint: Float = 0.0016
    /// How far above the bottom edge the floor under the boots sits, in points.
    static let floorInset: CGFloat = 9
    /// The middle between the drop at the spout and the handle, in metres from the jug's own centre.
    static let centreX: Float = 0.0085
    /// The same in points: how far left of the view's middle the jug's own centre is drawn.
    static var centreOffset: CGFloat { CGFloat(centreX / metresPerPoint) }
    static var shadowWidth: CGFloat { CGFloat(0.088 / metresPerPoint) }
    /// Points on screen for a metre of the model, for a slot of `height` points.
    static func pointsPerMetre(height: CGFloat) -> CGFloat {
        height / MacJugView.slot.height / CGFloat(metresPerPoint)
    }
    /// A long lens, close to the flat view of the artwork.
    static let fieldOfView: Float = 20
}

/// Owns the loaded model and puts the director's pose and water on it, once for each frame that
/// differs from the one before. `MacJugCanvas` asks it what to draw and when.
@available(macOS 15, *)
@MainActor @Observable
final class MacJugStage {
    enum Phase { case loading, ready, failed }

    /// What a screen tells the jug.
    struct Day: Equatable {
        var millilitres: Int
        var goal: Int
        var reduceMotion: Bool
        /// False while the jug cannot be seen (the popup is closed, another screen shows, it is
        /// scrolled out of view): nothing is worked out and nothing is drawn.
        var visible: Bool
        /// The ground behind the jug is dark: the glass is tinted to show against it.
        var dark = false
        /// More water is worth a bounce or a cheer, and runs over past the goal; without it only the
        /// level follows.
        var reactsToWater = true
        /// Low Power Mode or a hot Mac: the jug stands still and is drawn only when it changes.
        var saving = false
    }

    /// How much of what the moves name the model actually has. Anything missing fails the load.
    struct Fit: Equatable {
        /// Joints of the moves found in the model's skeleton, and the names of those that were not.
        var joints = 0
        var missingJoints: [String] = []
        /// Parts of the model the look below is put on by name, and are not there.
        var missingParts: [String] = []
        /// What is wrong between the model's glass and the water made for it; empty when it fits.
        var water: [String] = []
        /// Triangles of the water's body and of the pieces that run over, for the record.
        var waterTriangles = 0
        var spillTriangles = 0
    }

    /// What the canvas does after a moment has passed.
    struct Beat: Equatable {
        /// The picture differs from the one shown: draw it.
        var draws = false
        /// Nothing changes until the jug is told something: the clock can stop.
        var rests = true
        /// Frames a second the jug needs meanwhile.
        var rate = MacJugStage.idleRate
    }

    /// The model and its moves.
    struct Files {
        var model: URL
        var moves: URL
    }

    // MARK: Pace. Frames a second: a move or moving water, and the idle loop. Never the screen's
    // fastest for a character that only breathes.

    nonisolated static let livelyRate = 60
    nonisolated static let idleRate = 30
    /// Frames drawn after the last change: the skeleton reaches the mesh on the renderer's update.
    private static let settleFrames = 3

    // MARK: Look. What the renderer needs to draw the model like the artwork (the model file
    // carries the materials of the Blender scene; see docs/jug-character.md).

    private static let keyLightIntensity: Float = 2_600
    /// The studio light's brightness, as a power of two.
    private static let studioExponent: Float = 0.4
    private static let cobalt = NSColor(srgbRed: 0.07, green: 0.24, blue: 0.94, alpha: 1)
    /// The glass is one see-through layer in front of the water, so its tint decides both how the empty
    /// part reads against the ground and how much of the water's colour is left. On a dark ground a
    /// pale tint read as grey, so the dark glass is blue too, and lighter than the water.
    private struct Glass {
        var tint: NSColor
        var opacity: Float
    }
    private static let glassOnLight = Glass(tint: NSColor(srgbRed: 0.15, green: 0.40, blue: 0.98, alpha: 1), opacity: 0.30)
    private static let glassOnDark = Glass(tint: NSColor(srgbRed: 0.33, green: 0.55, blue: 1.00, alpha: 1), opacity: 0.16)
    /// The joint that lifts the whole jug in a jump, and the height (metres) at which the floor shadow
    /// is at its faintest: about the plain jump's.
    private static let carrierJoint = "cog"
    private static let liftRange: Float = 0.05
    private static let glassPart = "Jug_Glass", solidParts = ["Jug_Handle", "Jug_Drop"]
    /// The water the model file brought along. The app draws its own (`MacJugWaterMesh`); this one goes.
    private static let modelWaterPart = "Jug_Water"

    private(set) var phase = Phase.loading
    // Loading the model and showing its pixels are separate steps. The still stays over the canvas
    // until the renderer has shown frames of it, also in a held pose or with Reduce Motion.
    private(set) var hasDrawn = false
    /// How far off the floor the jug is, 0 (standing) ... 1 (a jump's height or more), in steps:
    /// what the floor shadow follows.
    private(set) var lift: CGFloat = 0
    /// Set by `load()`, also when the load fails for an incomplete fit.
    @ObservationIgnored private(set) var fit: Fit?
    /// Everything to draw, and the camera to draw it with, once loaded.
    @ObservationIgnored private(set) var root: Entity?
    @ObservationIgnored private(set) var camera: Entity?
    /// Called when there is something new to draw: the canvas starts its clock again.
    @ObservationIgnored var wake: (@MainActor () -> Void)?
    /// How many times the director was moved on and the model was posed: what the tests of "nothing
    /// happens while the jug is hidden" count.
    @ObservationIgnored private(set) var advances = 0
    @ObservationIgnored private(set) var poses = 0
    /// How many times the water's vertices were written (`MacJugWaterMesh.unseen`).
    var waterWrites: Int { water?.writes ?? 0 }
    @ObservationIgnored private var day = Day(millilitres: 0, goal: 4_000, reduceMotion: false, visible: true)
    @ObservationIgnored private var director: JugDirector?
    /// The pose in hand; the director writes into it again and again.
    @ObservationIgnored private var frame = JugDirector.Frame(joints: [])
    /// What was asked from outside, kept for a model that is still loading.
    @ObservationIgnored private var cue: JugCue?
    @ObservationIgnored private var mood = JugExpression.open
    @ObservationIgnored private var gaze: SIMD2<Float>?
    /// The joint that carries the whole jug, and how high it stands at rest (metres).
    @ObservationIgnored private var carrier: (joint: Int, rest: Float)?
    @ObservationIgnored private var skins: [Skin] = []
    @ObservationIgnored private var glass: [(entity: Entity, material: Int)] = []
    @ObservationIgnored private var water: MacJugWaterMesh?
    @ObservationIgnored private var spill: MacJugSpillPieces?
    /// One pose was asked for (`hold`): time stands still.
    @ObservationIgnored private var held = false
    /// Frames still to draw although nothing changes any more.
    @ObservationIgnored private var pending = 0
    /// The first live frames show the still picture's level; the real one follows once they are seen.
    @ObservationIgnored private var showsStillLevel = false
    @ObservationIgnored private var loading = false
    @ObservationIgnored private let files: @MainActor () -> Files?
    private static let log = Logger(subsystem: "app.daily-challenge.proof", category: "jug")

    /// What is taken away from this jug to see that the still picture stays (`MacJugFault`). Always
    /// nil in a release build.
    var fault: MacJugFault? {
        #if DEBUG
        injected
        #else
        nil
        #endif
    }
    #if DEBUG
    @ObservationIgnored var injected: MacJugFault?
    #endif

    private enum LoadFailure: Error {
        case filesMissing, noIdleMove, noSkeleton
        case jointsMissing([String]), partsMissing([String]), waterDoesNotFit([String])
        case asked(MacJugFault)
    }

    /// A part of the model that bends with the skeleton, reached through whichever of the two joint
    /// interfaces it arrived with.
    private struct Skin {
        enum Reach {
            case model(ModelEntity)
            case poses(Entity)
        }
        let reach: Reach
        /// For each joint of the model the matching joint of the moves (nil: left as loaded).
        let source: [Int?]
        /// The joints in hand, written again for every pose. They start as loaded.
        var transforms: [Transform]

        var entity: Entity {
            switch reach {
            case .model(let model): model
            case .poses(let entity): entity
            }
        }
    }

    /// `files` says where the model and its moves are (`MacJugAssets`); the tests hand in others.
    init(files: @escaping @MainActor () -> Files? = MacJugStage.bundled) {
        self.files = files
    }

    /// The jug's own files: in the built app, or in the checkout for a Debug build without one.
    static func bundled() -> Files? {
        guard let model = MacJugAssets.url(MacJugAssets.model.name, extension: MacJugAssets.model.extension),
              let moves = MacJugAssets.url(MacJugAssets.moves.name, extension: MacJugAssets.moves.extension) else { return nil }
        return Files(model: model, moves: moves)
    }

    // MARK: Loading

    /// Loads the model and its moves, and returns everything to draw. Nil when a file is missing or
    /// is not what the code expects: the still picture stays. Loads once; asked again, it answers
    /// with what it has.
    @discardableResult func load() async -> Entity? {
        if phase != .loading || loading { return root }
        loading = true
        defer { loading = false }
        let started = ContinuousClock.now
        do {
            guard let files = files() else { throw LoadFailure.filesMissing }
            let library = try JugClipLibrary(data: Data(contentsOf: files.moves))
            guard var director = JugDirector(library: library, progress: 0) else { throw LoadFailure.noIdleMove }
            let jug = try await Entity(contentsOf: files.model)
            var fit = bind(jug, to: library)
            fit.missingParts = dress(jug)
            guard !skins.isEmpty else {
                self.fit = fit
                throw LoadFailure.noSkeleton
            }
            // What is left holds the main thread for some hundredths of a second, step by step. Each
            // step takes a turn of its own, so a click that arrives meanwhile is answered in between.
            await Self.nextTurn()
            pour(into: &fit, library: library)
            self.fit = fit
            // A jug that moves only in part, whose glass hides the water or whose water does not lie in
            // its glass is worse than the still picture.
            guard fit.missingJoints.isEmpty else { throw LoadFailure.jointsMissing(fit.missingJoints) }
            guard fit.missingParts.isEmpty else { throw LoadFailure.partsMissing(fit.missingParts) }
            guard fit.water.isEmpty else { throw LoadFailure.waterDoesNotFit(fit.water) }

            await Self.nextTurn()
            let root = Entity()
            let camera = Self.makeCamera()
            root.addChild(jug)
            root.addChild(camera)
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
            await Self.nextTurn()

            // The day may have changed while the model loaded, and a screen may have asked for a face,
            // a look or a move already.
            director.reduceMotion = day.reduceMotion
            director.saving = day.saving
            director.setProgress(JugDirector.progress(millilitres: day.millilitres, goal: day.goal), animated: false)
            director.mood = mood.rawValue
            director.gaze = gaze
            if let cue { director.play(cue.move.rawValue, then: cue.then?.rawValue) }
            carrier = library.jointNames.firstIndex(of: Self.carrierJoint).map { ($0, library.rest[$0].translation.y) }
            frame = JugDirector.Frame(joints: library.rest)
            if !day.reduceMotion, !day.saving {
                // The still picture shows the nearest eighth of the goal. The live jug takes over at that
                // level and lets the water find its real one, so nothing jumps at the hand-over.
                let eighths = MacJugView.Still.eighths(millilitres: day.millilitres, goal: day.goal)
                director.setProgress(Float(eighths) / 8, animated: false)
                showsStillLevel = true
            }
            director.advance(by: 0, into: &frame)
            self.director = director
            apply(frame)
            self.root = root
            self.camera = camera
            pending = Self.settleFrames
            phase = .ready
            Self.log.notice("The 3D jug is ready after \(String(describing: ContinuousClock.now - started), privacy: .public).")
            wake?()
            return root
        } catch is CancellationError {
            // The jug's screen went away while the model was being read. Nothing is wrong with the
            // model: the still picture stays for now, and the jug loads when its screen is back.
            letGo()
            return nil
        } catch {
            Self.log.error("The 3D jug could not be loaded: \(String(describing: error), privacy: .public)")
            letGo()
            phase = .failed
            return nil
        }
    }

    /// Lets the main thread answer what is waiting for it (a click, a scroll) before the load goes on.
    /// A short sleep and not `Task.yield()`: a task that only yields can be picked up again before the
    /// main thread has looked at anything else. A load whose screen has gone away meanwhile does not
    /// wait and is finished all the same: its jug is ready when the screen is back.
    private static func nextTurn() async {
        try? await Task.sleep(for: .milliseconds(1))
    }

    /// The model is not going to be drawn (it did not load whole, or the Mac cannot draw it):
    /// nothing of it is kept.
    private func letGo() {
        root = nil
        camera = nil
        director = nil
        carrier = nil
        skins.removeAll()
        glass.removeAll()
        water = nil
        spill = nil
        pending = 0
        if lift != 0 { lift = 0 }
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
                skins.append(Skin(reach: .model(model), source: sources(model.jointNames), transforms: model.jointTransforms))
            } else if let pose = entity.components[SkeletalPosesComponent.self]?.poses.default {
                let all = pose.jointTransforms
                skins.append(Skin(reach: .poses(entity), source: sources(pose.jointNames),
                                  transforms: (all.startIndex..<all.endIndex).map { all[$0] }))
            }
        }
        let found = Set(skins.flatMap { $0.source.compactMap { $0 } })
        return Fit(joints: found.count,
                   missingJoints: library.jointNames.indices.filter { !found.contains($0) }.map { library.jointNames[$0] })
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
            if let index = materialOf[Self.modelWaterPart] {
                if materialOf.count == 1 {
                    // The model's own water is a part by itself: it is not drawn, bent or shaped at all.
                    skins.removeAll { $0.entity === entity }
                    entity.removeFromParent()
                    continue
                }
                // It shares a mesh with parts that are needed: a see-through surface still shines, so
                // nothing at all has to be a material without light.
                var nothing = UnlitMaterial(color: .clear)
                nothing.blending = .transparent(opacity: .init(floatLiteral: 0))
                nothing.writesDepth = false
                model.materials[index] = nothing
            }
            entity.components.set(model)
            if let index = materialOf[Self.glassPart], model.materials[index] is PhysicallyBasedMaterial {
                glass.append((entity, index))
                found.insert(Self.glassPart)
            }
        }
        tintGlass()
        return ([Self.glassPart] + Self.solidParts).filter { !found.contains($0) }
    }

    /// Makes the water and puts it into the glass: in the space the glass's skeleton lives in, which
    /// is where the director says the glass is. Writes into `fit` what does not agree.
    private func pour(into fit: inout Fit, library: JugClipLibrary) {
        guard let shell = glass.first?.entity else { return }
        let vessel = library.water
        // The moves' idea of the glass's joints has to be the model's: the same joints, each where
        // the moves think it is (the pose may differ a little; a joint turned another way round may not).
        if let skin = skins.first(where: { $0.entity === shell }) {
            for joint in vessel.chain {
                guard let index = skin.source.firstIndex(of: joint), index < skin.transforms.count else {
                    fit.water.append("the glass does not bend with the joint \(library.jointNames[joint])")
                    continue
                }
                let loaded = skin.transforms[index], rest = library.rest[joint]
                let turned = abs(simd_dot(loaded.rotation.vector, rest.rotation))
                if simd_distance(loaded.translation, rest.translation) > 0.0005 || turned < 0.99 {
                    fit.water.append("the joint \(library.jointNames[joint]) rests elsewhere in the model than in the moves")
                }
            }
        } else {
            fit.water.append("the glass has no skeleton")
        }
        // Where the glass's joint stands as the model was built, by the model's own account: there
        // the vessel has to lie in the glass's own points.
        let name = vessel.chain.last.map { library.jointNames[$0] } ?? ""
        let built = shell.components[ModelComponent.self]?.mesh.contents.skeletons.lazy.flatMap(\.joints)
            .first { $0.name.split(separator: "/").last.map(String.init) == name }?.inverseBindPoseMatrix.inverse
        if built == nil { fit.water.append("the model does not say where the joint \(name) was built") }
        // The moves' up has to be the picture's up.
        let up = shell.convert(direction: vessel.up, to: nil)
        if simd_length(up) < 1e-6 || simd_normalize(up).y < 0.999 {
            fit.water.append("the water's up is not the model's")
        }
        // The vessel has to lie in this glass: inside it, and nearly as large.
        let place = built ?? matrix_identity_float4x4
        var low = SIMD3<Float>(repeating: .infinity), high = SIMD3<Float>(repeating: -.infinity)
        for point in vessel.points {
            let placed = place * SIMD4(point, 1)
            low = simd_min(low, SIMD3(placed.x, placed.y, placed.z))
            high = simd_max(high, SIMD3(placed.x, placed.y, placed.z))
        }
        var glassLow = SIMD3<Float>(repeating: .infinity), glassHigh = SIMD3<Float>(repeating: -.infinity)
        for part in shell.components[ModelComponent.self]?.mesh.contents.models.flatMap(\.parts) ?? []
        where part.id == Self.glassPart {
            for position in part.positions.elements {
                glassLow = simd_min(glassLow, position)
                glassHigh = simd_max(glassHigh, position)
            }
        }
        let margin = SIMD3<Float>(repeating: 0.0003)
        let inside = all(low .>= glassLow - margin) && all(high .<= glassHigh + margin)
        let fills = all((high - low) .>= (glassHigh - glassLow) * 0.9)
        if !inside || !fills { fit.water.append("the water's vessel does not lie in the model's glass") }
        guard fit.water.isEmpty else { return }
        do {
            if fault == .water { throw LoadFailure.asked(.water) }
            let water = try MacJugWaterMesh(vessel: vessel)
            let spill = try MacJugSpillPieces(up: vessel.up)
            shell.addChild(water.entity)
            shell.addChild(spill.entity)
            self.water = water
            self.spill = spill
            fit.waterTriangles = water.triangles
            fit.spillTriangles = spill.triangles
        } catch {
            fit.water.append("the water's mesh could not be made: \(error)")
        }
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

    private static func makeCamera() -> Entity {
        let framing = MacJugFraming.self
        let height = Float(framing.viewSize.height) * framing.metresPerPoint
        let centre = SIMD3<Float>(framing.centreX, height / 2 - Float(framing.floorInset) * framing.metresPerPoint, 0)
        let distance = height / 2 / tan(framing.fieldOfView / 2 * .pi / 180)
        let camera = Entity()
        camera.components.set(PerspectiveCameraComponent(near: 0.05, far: 5, fieldOfViewInDegrees: framing.fieldOfView))
        // From slightly above, as in the artwork.
        camera.look(at: centre, from: centre + SIMD3<Float>(0, 0.03, distance), relativeTo: nil)
        return camera
    }

    private static func keyLight() -> Entity {
        let light = Entity()
        light.components.set(DirectionalLightComponent(color: NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1),
                                                       intensity: keyLightIntensity))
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

    /// RealityKit's renderer with the loaded jug in it, set as the jug is drawn: by the canvas, and
    /// by the offscreen pictures the tests take. Nil until the model has loaded.
    func makeRenderer() throws -> RealityRenderer? {
        guard let root, let camera else { return nil }
        let renderer = try RealityRenderer()
        renderer.entities.append(root)
        renderer.activeCamera = camera
        // Plain, sharp drawing in the app's own colours, on nothing: the popup shows through.
        renderer.cameraSettings.antialiasing = .multisample4X
        renderer.cameraSettings.colorBackground = .color(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0))
        return renderer
    }

    // MARK: Running

    /// The jug can be seen, as far as its screen knows. The canvas adds what only a view can know:
    /// its window and whether the app is hidden.
    var isVisible: Bool { day.visible }

    /// Frames a second the jug needs now.
    var rate: Int { director?.pace == .lively ? Self.livelyRate : Self.idleRate }

    func dayChanged(from old: Day, to new: Day) {
        day = new
        if new.dark != old.dark {
            tintGlass()
            pending = Self.settleFrames
        }
        defer { wake?() }
        guard var director else { return }
        director.reduceMotion = new.reduceMotion
        director.saving = new.saving
        let progress = JugDirector.progress(millilitres: new.millilitres, goal: new.goal)
        let waterChanged = new.goal != old.goal || new.millilitres != old.millilitres
        if waterChanged { showsStillLevel = false }
        if held {
            director.setProgress(progress, animated: false)
            director.settleWater()
            director.advance(by: 0, into: &frame)
            apply(frame)
        } else if new.goal != old.goal {
            director.setProgress(progress)
        } else if new.millilitres != old.millilitres {
            if new.reactsToWater {
                director.waterChanged(from: old.millilitres, to: new.millilitres, goal: new.goal)
            } else {
                director.setProgress(progress)
            }
        } else if showsStillLevel, new.reduceMotion || new.saving {
            // Standing still, the real level shows at once.
            showsStillLevel = false
            director.setProgress(progress, animated: false)
        }
        self.director = director
    }

    /// A click on the jug: it waves.
    func tapped() {
        director?.play(JugDirector.tapMove)
        wake?()
    }

    /// The body move playing now; nil until the model has loaded.
    var currentMove: String? { director?.currentMove }
    /// The share of the jug's volume that shows now; nil until the model has loaded.
    var fill: Float? { director?.fill }
    /// Water is running over the lip, or about to.
    var isSpilling: Bool { director?.isSpilling ?? false }

    /// Starts a move asked for from outside (`MacJugView.cue`). A held pose stays.
    func play(_ cue: JugCue) {
        self.cue = cue
        guard !held else { return }
        director?.play(cue.move.rawValue, then: cue.then?.rawValue)
        wake?()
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
        // No time passes in a held pose: the change is there at once, and is drawn now.
        if held {
            director.settleFace()
            director.advance(by: 0, into: &frame)
            apply(frame)
        }
        self.director = director
        wake?()
    }

    /// The canvas has shown this many frames of the model. With the second the still picture can go,
    /// and the water finds its real level.
    func presented(_ frames: Int) {
        guard phase == .ready, !hasDrawn, frames >= 2 else { return }
        hasDrawn = true
        guard showsStillLevel else { return }
        showsStillLevel = false
        director?.setProgress(JugDirector.progress(millilitres: day.millilitres, goal: day.goal), stirred: false)
    }

    /// The picture has to be drawn again although the jug did not change: its size did.
    func redraw() {
        pending = Self.settleFrames
        wake?()
    }

    /// The Mac cannot draw the model: the still picture takes its place for good, at the day's
    /// level and with the shadow of a standing jug, and the model is let go.
    func drawingFailed() {
        guard phase != .failed else { return }
        if hasDrawn { hasDrawn = false }
        phase = .failed
        letGo()
    }

    /// A moment has passed on the canvas's clock. Works out the pose for it, puts it on the model if
    /// it differs, and says whether to draw and whether to go on. Hidden, it does nothing at all.
    @discardableResult func tick(_ seconds: TimeInterval) -> Beat {
        guard phase == .ready, day.visible else { return Beat() }
        guard !held, director != nil else {
            let draws = takeFrame()
            return Beat(draws: draws, rests: pending == 0 && hasDrawn)
        }
        // In place: a copy of the director would copy its tables as soon as it wrote to them.
        director?.advance(by: Float(seconds), into: &frame)
        advances += 1
        let pace = director?.pace ?? .still
        if director?.frameChanged ?? false {
            apply(frame)
            pending = Self.settleFrames
        }
        let draws = takeFrame()
        return Beat(draws: draws, rests: pace == .still && pending == 0 && hasDrawn,
                    rate: pace == .lively ? Self.livelyRate : Self.idleRate)
    }

    /// One of the frames still to draw is drawn now, if there is one.
    private func takeFrame() -> Bool {
        guard pending > 0 else { return false }
        pending -= 1
        return true
    }

    /// Puts one pose on the model, with still water at `share` of what the jug holds: for pictures
    /// drawn outside the app's own clock.
    func hold(_ joints: [JugTransform], share: Float) {
        guard let library = director?.library else { return }
        held = true
        var frame = JugDirector.Frame(joints: joints)
        let place = JugDirector.place(joints, along: library.water.chain)
        frame.vessel = place
        frame.water = JugWaterMotion(share: share).surface(in: library.water, turn: JugDirector.turn(place),
                                                           side: JugDirector.side(of: library))
        apply(frame, exactly: true)
        pending = Self.settleFrames
    }

    private func apply(_ frame: JugDirector.Frame, exactly: Bool = false) {
        poses += 1
        if let carrier {
            // In tenths, so the view is asked to draw the shadow again only when it would look different.
            let height = (frame.joints[carrier.joint].translation.y - carrier.rest) / Self.liftRange
            let steps = CGFloat((min(1, max(0, height)) * 10).rounded() / 10)
            if steps != lift { lift = steps }
        }
        for index in skins.indices {
            let source = skins[index].source
            for joint in source.indices where joint < skins[index].transforms.count {
                if let from = source[joint] { skins[index].transforms[joint] = Transform(frame.joints[from]) }
            }
            switch skins[index].reach {
            case .model(let model):
                model.jointTransforms = skins[index].transforms
            case .poses(let entity):
                guard var component = entity.components[SkeletalPosesComponent.self],
                      var pose = component.poses.default else { continue }
                pose.jointTransforms = JointTransforms(skins[index].transforms)
                component.poses.default = pose
                entity.components.set(component)
            }
        }
        if let water {
            water.entity.transform.matrix = frame.vessel
            water.show(frame.water, exactly: exactly)
        }
        spill?.show(frame.spill, puddle: frame.puddle, size: frame.puddleSize)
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
