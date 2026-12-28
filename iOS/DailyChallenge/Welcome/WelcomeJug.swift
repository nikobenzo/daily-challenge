import SwiftUI

/// The jug of the welcome: the live 3D jug (`JugCharacterView`), at whatever size its frame has.
/// The frame is the standing jug's own box (lip to boots, drop to handle); the floor shadow and
/// the room a jump needs lie outside it.
///
/// This is the one place the welcome draws a jug. The live jug shows its own still picture while
/// the model loads and when it cannot load, and stands still with Reduce Motion.
struct WelcomeJug: View {
    /// What the jug is doing in the scene showing.
    enum Mood: Equatable {
        /// Scene 1: looking up at the drop above it.
        case watching
        /// Scene 2: at rest between glasses, bouncing for each one.
        case pouring
        /// The last scene: pleased.
        case proud
    }

    let millilitres: Int
    var goal = 4_000
    var mood = Mood.pouring
    /// A move to play: a new value starts it.
    var cue: JugCue?
    var dropFallen = true
    /// False while the scene showing has no jug: it holds its pose instead of moving unseen.
    var showing = true
    @Environment(\.trackerPopupVisible) private var visible

    /// The jug's places in the canvas its pictures are drawn on (960 x 1240 units, 7.5 to a point
    /// of the live jug at its standard size; design/brand-art/README.md): the standing jug's own
    /// box, and the slot `JugCharacterView` lays itself out in.
    private enum Canvas {
        static let box = CGRect(x: 71, y: 303, width: 818, height: 906)
        static let slot = CGRect(x: 0, y: 196, width: 960, height: 1_050)
        /// Follow the drop from the top left to just above the opening. The live director
        /// eases the gaze between the two points.
        static let above = CGPoint(x: -120, y: -460)
        static let opening = CGPoint(x: box.minX + box.width * WelcomeJug.mouth, y: -600)
    }

    /// Width over height of the jug's box: lay the jug out in a frame of this shape.
    static let aspect = Canvas.box.width / Canvas.box.height
    /// Where the falling drop of scene 1 hangs: over the jug's mouth, as a part of the box's width
    /// from its left edge.
    nonisolated static let mouth: CGFloat = 0.4

    /// The height the live jug is laid out at. It is drawn once at this size and scaled to its
    /// frame, so it can travel and shrink between scenes without being laid out anew on the way.
    private static let drawn: CGFloat = 340

    var body: some View {
        GeometryReader { proxy in
            // Points per canvas unit in this frame, and in the jug as it is drawn.
            let unit = min(proxy.size.width / Canvas.box.width, proxy.size.height / Canvas.box.height)
            let drawnUnit = Self.drawn / Canvas.slot.height
            let drop = dropFallen ? Canvas.opening : Canvas.above
            JugCharacterView(millilitres: millilitres, goal: goal, height: Self.drawn, cue: cue,
                             expression: mood == .proud ? .happy : .open,
                             lookAt: mood == .watching
                                 ? CGPoint(x: (drop.x - Canvas.slot.minX) * drawnUnit,
                                           y: (drop.y - Canvas.slot.minY) * drawnUnit)
                                 : nil,
                             wavesOnTap: false)
                .environment(\.trackerPopupVisible, visible && showing)
                .scaleEffect(unit / drawnUnit)
                .offset(y: (Canvas.slot.midY - Canvas.box.midY) * unit)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityHidden(true)
    }
}

/// The drop of scene 1: the brand's drop, round and lit from the top left like the jug's own.
struct WelcomeDrop: View {
    var body: some View {
        GeometryReader { proxy in
            Image(systemName: "drop.fill")
                .resizable().scaledToFit()
                .foregroundStyle(LinearGradient(colors: [Brand.accent.mix(with: .white, by: 0.22), Brand.accent,
                                                         Brand.accent.mix(with: .black, by: 0.16)],
                                                startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay {
                    // The light on its shoulder.
                    Ellipse().fill(Color.white.opacity(0.55))
                        .frame(width: proxy.size.width * 0.16, height: proxy.size.height * 0.2)
                        .rotationEffect(.degrees(24))
                        .blur(radius: proxy.size.width * 0.04)
                        .offset(x: -proxy.size.width * 0.14, y: proxy.size.height * 0.12)
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityHidden(true)
    }
}
