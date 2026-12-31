import SwiftUI

/// The water jug as a 3D character on the Mac, the iPhone's `JugCharacterView`: it idles, glances
/// about and blinks, its water stands where the day's total really stands in a jug that is full at
/// the goal, it bounces for a glass, cheers for the goal, runs over for water past the goal and
/// waves when clicked. docs/jug-character.md says what it does and why.
///
/// A still picture of the jug at about the same water level (`JugFill0` … `JugFill8`) shows while
/// the model loads and stays if it cannot be drawn, so the slot is never empty. On macOS 14, which
/// lacks what the water is drawn with, the still picture is all there is.
///
/// The jug moves only where `\.trackerPopupVisible` is true (it is false unless a screen sets it).
struct MacJugView: View {
    let millilitres: Int
    /// The day's water goal: a full jug.
    var goal = 4_000
    /// The height of the jug's slot in points. The width, the drawn area around it, the floor shadow
    /// and the stand-in all follow from it (`Layout`). The model is drawn at the screen's own scale,
    /// so it is sharp at any size.
    var height: CGFloat = 170
    /// A move asked for from outside: hand over a new `JugCue` to start one (the same move again is
    /// a new cue too). A cue that is already there when the jug appears plays once the model has
    /// loaded. With Reduce Motion the jug stands still and no cue plays.
    var cue: JugCue? = nil
    /// What the face wears while no move brings an expression of its own.
    var expression = JugExpression.open
    /// A click makes the jug wave.
    var wavesOnClick = true
    /// More water makes the jug bounce, the glass that reaches the goal makes it cheer, and water
    /// past the goal runs over the lip. Without it only the level follows.
    var reactsToWater = true
    /// A point for the eyes to look at, in this view's own coordinates (points from the top left of
    /// the slot; it may lie outside the slot). Nil: the jug glances about by itself.
    var lookAt: CGPoint? = nil
    /// The soft shadow under the boots. The Mac's screens stand the jug on a flat floor of their
    /// own (`JugActor`), so they turn it off.
    var shadow = true

    /// The room the jug takes in the layout at the iPhone's standard size, which every size is a
    /// multiple of. It is drawn in a larger area (`MacJugFraming.viewSize`) that overhangs the top and
    /// the sides, so a jump or a lean is not cut off and does not push the rows around it.
    nonisolated static let slot = CGSize(width: 128, height: 140)
    /// The brand's cobalt, for the floor shadow on a light ground.
    nonisolated static let cobalt = Color(.sRGB, red: 0x12 / 255, green: 0x3C / 255, blue: 0xF0 / 255)

    /// Where everything goes for a slot of one height. All of it is the standard size's layout
    /// (`slot`, `MacJugFraming`) times `scale`.
    struct Layout: Equatable, Sendable {
        let scale: CGFloat
        /// The room the jug takes in the layout.
        var slot: CGSize { CGSize(width: MacJugView.slot.width * scale, height: MacJugView.slot.height * scale) }
        /// The area the model is drawn in: bottom edge and middle on the slot's, with room above for
        /// a jump and at the sides for a lean.
        var view: CGSize { CGSize(width: MacJugFraming.viewSize.width * scale, height: MacJugFraming.viewSize.height * scale) }
        /// The still picture: as wide as the slot, taller than it (the stills keep a jump's headroom).
        var still: CGSize { CGSize(width: Still.size.width * scale, height: Still.size.height * scale) }
        /// How far the still's bottom edge sits above the slot's.
        var stillLift: CGFloat { Still.lift * scale }
        var shadow: CGSize { CGSize(width: MacJugFraming.shadowWidth * scale, height: 7 * scale) }
        var shadowBlur: CGFloat { 3.5 * scale }
        /// The shadow's centre from the slot's bottom middle: left, and up to the floor line.
        var shadowOffset: CGSize {
            CGSize(width: -MacJugFraming.centreOffset * scale, height: (3.5 - MacJugFraming.floorInset) * scale)
        }
        /// The middle between the jug's eyes, from the slot's top left.
        var eyes: CGPoint { CGPoint(x: 41 * scale, y: 51 * scale) }

        init(height: CGFloat) {
            scale = max(height, 1) / MacJugView.slot.height
        }
    }

    /// The still pictures of the standing jug (`iOS/Shared/Brand.xcassets`, from design/brand-art).
    /// They were drawn from the iPhone's stage, which is this one: 128 points wide of its 176, from
    /// 29.87 points below its top edge to 0.8 above its bottom edge, so a still laid out by `Layout`
    /// covers the live model exactly.
    enum Still {
        nonisolated static let size = CGSize(width: 128, height: 1_240 / 7.5)
        nonisolated static let lift: CGFloat = 0.8

        /// The picture for a water level, in eighths of the day's goal: `JugFill0` only with no water
        /// at all and `JugFill8` only once the goal is reached.
        nonisolated static func name(millilitres: Int, goal: Int) -> String {
            "JugFill\(eighths(millilitres: millilitres, goal: goal))"
        }

        /// The eighths of the goal the picture for a day shows, 0...8.
        nonisolated static func eighths(millilitres: Int, goal: Int) -> Int {
            guard millilitres > 0, goal > 0 else { return 0 }
            guard millilitres < goal else { return 8 }
            return min(7, max(1, Int((Double(millilitres) / Double(goal) * 8).rounded())))
        }
    }

    var body: some View {
        Group {
            if #available(macOS 15, *) {
                MacJugLive(millilitres: millilitres, goal: goal, height: height, cue: cue, expression: expression,
                           lookAt: lookAt, wavesOnClick: wavesOnClick, reactsToWater: reactsToWater, shadow: shadow)
            } else {
                MacJugStandIn(millilitres: millilitres, goal: goal, height: height, shadow: shadow)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spokenName(goal: goal))
        .accessibilityValue(Self.spokenValue(millilitres: millilitres, goal: goal))
    }

    /// What VoiceOver calls the jug, and what it says is in it: the iPhone's words.
    nonisolated static func spokenName(goal: Int) -> String {
        goal == 4_000 ? "Four-litre water jug" : "Water jug"
    }

    nonisolated static func spokenValue(millilitres: Int, goal: Int) -> String {
        "\(millilitres) of \(goal.formatted()) millilitres\(millilitres > goal ? ", goal exceeded" : "")"
    }

    /// The direction from the eyes to a point, as the director takes it: in proportion to its
    /// distance from them, up to `farthestLook` of the way to the edge of the eye for a point a
    /// slot's height away or more (at the very edge the pupils all but leave the eye).
    nonisolated static func gaze(toward point: CGPoint, in layout: Layout) -> SIMD2<Float> {
        let reach = layout.slot.height
        var direction = SIMD2(Float((point.x - layout.eyes.x) / reach), Float((layout.eyes.y - point.y) / reach))
        let length = (direction * direction).sum().squareRoot()
        if length > 1 { direction /= length }
        return direction * farthestLook
    }

    nonisolated static let farthestLook: Float = 0.8
}

/// A still picture of the jug by its name in the iPhone's catalogue (`JugCheer`, `JugHappy`,
/// `JugHello`, `JugJump`, `JugSleep`, `JugFill0` … `JugFill8`): the dark file on a dark ground, and
/// nothing at all, rather than a crash, where the file is missing.
struct MacJugPicture: View {
    let name: String
    /// Nil: the picture fills the room it is given and keeps its shape. A number: the jug's slot at
    /// that height, with the picture placed in it exactly as `MacJugView` places its stand-in, so one
    /// can take the other's place without anything moving.
    var height: CGFloat? = nil
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let picture = MacJugAssets.picture(name, dark: colorScheme == .dark) {
            // Shrunk once to the pixels it covers: the display would shrink it roughly (`SharpPicture`).
            let image = SharpImage(key: colorScheme == .dark ? name + "-dark" : name, source: picture)
            if let height {
                let layout = MacJugView.Layout(height: height)
                image.frame(width: layout.still.width, height: layout.still.height)
                    .offset(y: -layout.stillLift)
                    .frame(width: layout.slot.width, height: layout.slot.height, alignment: .bottom)
            } else {
                image.aspectRatio(CGSize(width: picture.width, height: picture.height), contentMode: .fit)
            }
        }
    }
}

/// The jug where it cannot be drawn live (macOS 14): the still picture for the day's water in the
/// jug's slot, on the same soft shadow. It is what the live jug shows too until its first frames.
struct MacJugStandIn: View {
    let millilitres: Int
    var goal = 4_000
    var height: CGFloat = 170
    var shadow = true

    var body: some View {
        MacJugSlot(millilitres: millilitres, goal: goal, height: height, lift: 0, showsStill: true, shadow: shadow) { EmptyView() }
    }
}

/// The jug's slot: the soft shadow where the boots stand, the live picture if there is one, and the
/// still picture over it for as long as the live one has not been shown.
private struct MacJugSlot<Live: View>: View {
    let millilitres: Int
    let goal: Int
    let height: CGFloat
    /// How far off the floor the jug is, 0 ... 1: the shadow thins out and spreads.
    let lift: CGFloat
    let showsStill: Bool
    var shadow = true
    @ViewBuilder let live: () -> Live
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let layout = MacJugView.Layout(height: height)
        ZStack(alignment: .bottom) {
            // Neither the 3D view nor the still has a floor to cast a shadow on.
            if shadow {
                Ellipse().fill(colorScheme == .dark ? Color.black.opacity(0.34) : MacJugView.cobalt.opacity(0.18))
                    .frame(width: layout.shadow.width, height: layout.shadow.height)
                    .scaleEffect(1 + 0.25 * lift)
                    .opacity(1 - 0.45 * lift)
                    .blur(radius: layout.shadowBlur * (1 + lift))
                    .offset(layout.shadowOffset)
            }
            live()
            if showsStill {
                MacJugPicture(name: MacJugView.Still.name(millilitres: millilitres, goal: goal), height: height)
                    .transition(.opacity)
            }
        }
        .frame(width: layout.slot.width, height: layout.slot.height, alignment: .bottom)
    }
}

/// The live jug, where RealityKit can draw it.
@available(macOS 15, *)
private struct MacJugLive: View {
    let millilitres: Int
    let goal: Int
    let height: CGFloat
    let cue: JugCue?
    let expression: JugExpression
    let lookAt: CGPoint?
    let wavesOnClick: Bool
    let reactsToWater: Bool
    var shadow = true
    @Environment(\.trackerReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.trackerPopupVisible) private var visible
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jugSavingOverride) private var savingOverride
    @State private var stage = MacJugStage()
    /// False while the jug is scrolled out of view.
    @State private var onScreen = true
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    /// Low Power Mode or a hot Mac: the cheapest presentation.
    private var saving: Bool { savingOverride ?? MacJugPower.shared.isSaving }

    var body: some View {
        let stage = self.stage
        let layout = MacJugView.Layout(height: height)
        MacJugSlot(millilitres: millilitres, goal: goal, height: height, lift: stage.lift, showsStill: !stage.hasDrawn,
                   shadow: shadow) {
            if stage.phase != .failed {
                MacJugCanvas(stage: stage)
                    .frame(width: layout.view.width, height: layout.view.height)
                    // The model is there at once; the still fades away over it, so the jug never thins out.
                    .opacity(stage.phase == .ready ? 1 : 0)
                    .animation(nil, value: stage.phase)
                    .allowsHitTesting(false)
                    .task { await stage.load() }
            }
        }
        .animation(.easeOut(duration: 0.18), value: stage.hasDrawn)
        .contentShape(Rectangle())
        .gesture(TapGesture().onEnded { stage.tapped() }, isEnabled: wavesOnClick)
        .onScrollVisibilityChange(threshold: 0.02) { onScreen = $0 }
        .onChange(of: MacJugStage.Day(millilitres: millilitres, goal: goal, reduceMotion: reduceMotion,
                                      visible: visible && onScreen, dark: colorScheme == .dark,
                                      reactsToWater: reactsToWater, saving: saving),
                  initial: true) { old, new in
            stage.dayChanged(from: old, to: new)
        }
        .onChange(of: cue, initial: true) { _, cue in
            if let cue { stage.play(cue) }
        }
        .onChange(of: expression, initial: true) { _, expression in stage.wear(expression) }
        .onChange(of: lookAt.map { MacJugView.gaze(toward: $0, in: layout) }, initial: true) { _, gaze in stage.look(gaze) }
    }
}
