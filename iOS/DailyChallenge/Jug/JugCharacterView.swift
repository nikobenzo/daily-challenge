import OSLog
import RealityKit
import simd
import SwiftUI

/// The water jug on Today as a 3D character: it idles, glances about and blinks, its water follows
/// the day's total, it bounces for a glass, cheers for the goal and waves when tapped.
///
/// The flat `WaterJugView` shows while the model loads and stays if it cannot load, so Today never
/// goes without a jug. `JugDirector` decides the pose; this view only draws it.
struct JugCharacterView: View {
    let millilitres: Int
    /// The day's water goal: a full jug.
    var goal = 4_000
    @Environment(\.trackerReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.trackerPopupVisible) private var visible
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var stage = JugStage()
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }

    /// The room the jug takes in the layout. It is drawn in a taller area (`JugStage.viewSize`) that
    /// overhangs the top, so a jump has headroom without pushing the rows around it.
    static let slot = CGSize(width: 120, height: 136)

    var body: some View {
        let stage = self.stage
        ZStack(alignment: .bottom) {
            if stage.phase != .ready {
                WaterJugView(millilitres: millilitres, goal: goal)
                    .frame(width: Theme.Size.jug.width + 8, height: Theme.Size.jug.height + 14)
                    .transition(.opacity)
            }
            if stage.phase != .failed {
                ZStack(alignment: .bottom) {
                    // A soft shadow where the boots stand; the 3D view has no floor to cast one on.
                    Ellipse().fill(.black.opacity(0.10))
                        .frame(width: 46, height: 6).blur(radius: 3)
                        .offset(x: -JugStage.centreOffset, y: 3 - JugStage.floorInset)
                    RealityView { content in
                        content.camera = .virtual
                        guard let jug = await stage.load() else { return }
                        content.add(jug)
                        stage.updates = content.subscribe(to: SceneEvents.Update.self) { event in
                            let seconds = event.deltaTime
                            MainActor.assumeIsolated { stage.tick(seconds) }
                        }
                    }
                }
                .frame(width: JugStage.viewSize.width, height: JugStage.viewSize.height)
                .opacity(stage.phase == .ready ? 1 : 0)
                .allowsHitTesting(false)
            }
        }
        .frame(width: Self.slot.width, height: Self.slot.height, alignment: .bottom)
        .animation(.easeOut(duration: 0.25), value: stage.phase)
        .contentShape(Rectangle())
        .onTapGesture { stage.tapped() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(goal == 4_000 ? "Four-litre water jug" : "Water jug")
        .accessibilityValue("\(millilitres) of \(goal.formatted()) millilitres\(millilitres > goal ? ", goal exceeded" : "")")
        .onChange(of: JugStage.Day(millilitres: millilitres, goal: goal, reduceMotion: reduceMotion, visible: visible),
                  initial: true) { old, new in
            stage.dayChanged(from: old, to: new)
        }
    }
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
    }

    // MARK: Framing. One number sets the jug's size; the camera follows from it.

    /// The drawn area in points: the jug's slot, plus headroom above it for a jump.
    static let viewSize = CGSize(width: 120, height: 166)
    /// Metres of the model shown per point. The jug is about 0.19 m wide and 0.205 m tall.
    private static let metresPerPoint: Float = 0.0019
    /// How far above the bottom edge the floor under the boots sits, in points.
    static let floorInset: CGFloat = 8
    /// The middle between the drop at the spout and the handle, in metres from the jug's own centre.
    private static let centreX: Float = 0.0105
    /// The same in points: how far left of the view's middle the jug's own centre is drawn.
    static var centreOffset: CGFloat { CGFloat(centreX / metresPerPoint) }
    /// A long lens, close to the flat view of the artwork.
    private static let fieldOfView: Float = 20
    private static let keyLightIntensity: Float = 1_800

    private(set) var phase = Phase.loading
    /// Keeps the per-frame subscription alive for as long as the view shows.
    @ObservationIgnored var updates: EventSubscription?
    @ObservationIgnored private var day = Day(millilitres: 0, goal: 4_000, reduceMotion: false, visible: true)
    @ObservationIgnored private var director: JugDirector?
    @ObservationIgnored private var skins: [Skin] = []
    @ObservationIgnored private var water: Water?
    @ObservationIgnored private var shown: JugDirector.Frame?
    private static let log = Logger(subsystem: "app.daily-challenge.ios", category: "jug")

    private enum LoadFailure: Error { case filesMissing, noIdleMove, noSkeleton }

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
        /// For each weight of the model's blend shape, its place in `JugWater.shapes`.
        let source: [Int?]
    }

    // MARK: Loading

    /// Loads the model and its moves, and returns everything to put in the view. Nil when a file is
    /// missing or is not what the code expects: the flat jug then stays.
    func load() async -> Entity? {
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
            bind(jug, to: library)
            guard !skins.isEmpty else { throw LoadFailure.noSkeleton }
            if water == nil { Self.log.notice("The jug's water has no blend shapes; its level will not move.") }

            // The day may have changed while the model loaded.
            director.reduceMotion = day.reduceMotion
            director.setProgress(JugDirector.progress(millilitres: day.millilitres, goal: day.goal), animated: false)
            let first = director.advance(by: 0)
            self.director = director
            apply(first)

            let root = Entity()
            root.addChild(jug)
            root.addChild(Self.camera())
            root.addChild(Self.keyLight())
            phase = .ready
            return root
        } catch {
            Self.log.error("The 3D jug could not be loaded: \(String(describing: error), privacy: .public)")
            phase = .failed
            return nil
        }
    }

    private func bind(_ jug: Entity, to library: JugClipLibrary) {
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
    }

    private static func water(on entity: Entity, shapes: [String]) -> Water? {
        if entity.components[BlendShapeWeightsComponent.self] == nil, entity.name.contains("Water"),
           let model = entity.components[ModelComponent.self] {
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

    // MARK: Running

    func dayChanged(from old: Day, to new: Day) {
        day = new
        guard var director else { return }
        director.reduceMotion = new.reduceMotion
        if new.goal != old.goal {
            director.setProgress(JugDirector.progress(millilitres: new.millilitres, goal: new.goal))
        } else if new.millilitres != old.millilitres {
            director.waterChanged(from: old.millilitres, to: new.millilitres, goal: new.goal)
        }
        self.director = director
    }

    func tapped() {
        director?.play(JugDirector.tapMove)
    }

    /// One drawn frame has passed.
    func tick(_ seconds: TimeInterval) {
        guard phase == .ready, day.visible, var director else { return }
        let frame = director.advance(by: Float(seconds))
        self.director = director
        apply(frame)
    }

    private func apply(_ frame: JugDirector.Frame) {
        guard frame != shown else { return }
        shown = frame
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
