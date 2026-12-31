import ChallengeCore
import SwiftUI

/// The app's one character: the 3D jug, filled to the day's water, standing on its flat floor.
/// At most one is on a screen (docs/design-system.md#one-actor).
///
/// It is the iPhone's jug (`MacJugView`, docs/jug-character.md): it breathes and glances about
/// while the popup is open, bounces for a glass and cheers for the goal. Where it cannot be drawn
/// live (macOS 14, a Mac without Metal) and with Reduce Motion it is the still picture of the same
/// jug, so the room it takes never changes.
struct JugActor: View {
    /// A moment the jug acts out instead of standing: its move where it can move, its still
    /// picture where it cannot.
    enum Pose: String {
        case cheer = "JugCheer", happy = "JugHappy", hello = "JugHello", jump = "JugJump", sleep = "JugSleep"

        var move: JugMove? {
            switch self {
            case .cheer: .cheer
            case .hello: .hello
            case .jump: .jump
            case .sleep: .sleep
            case .happy: nil
            }
        }

        var expression: JugExpression {
            switch self {
            case .sleep: .asleep
            case .cheer, .happy, .hello, .jump: .happy
            }
        }
    }

    let millilitres: Int
    var goal = Challenge.Targets.standard.water.goal
    /// The height of the jug's picture from the top of its headroom to its boots; the jug's room
    /// is 0.774 times as wide. A jump or a lean may overhang it without moving anything.
    var height: CGFloat = 180
    /// A pose that is played once when the jug appears.
    var pose: Pose?
    var floor = true
    /// A click makes the jug wave.
    var wavesOnClick = true
    @Environment(\.trackerReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var cue: JugCue?

    /// The still pictures are 604 × 780.
    static let aspect: CGFloat = 604.0 / 780.0
    /// The jug's slot (`MacJugView.slot`) as a share of its picture's height.
    private static let slotShare = MacJugView.slot.height / MacJugView.Still.size.height
    private var slotHeight: CGFloat { height * Self.slotShare }
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }

    var body: some View {
        ZStack(alignment: .bottom) {
            if floor {
                // Under the boots, which stand left of the middle: the handle takes the right.
                ToyFloor(width: height * 0.56)
                    .offset(x: -MacJugView.Layout(height: slotHeight).shadowOffset.width.magnitude, y: -height * 0.012)
            }
            jug
                .frame(width: height * Self.aspect, height: height, alignment: .bottom)
                .padding(.bottom, floor ? height * 0.03 : 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MacJugView.spokenName(goal: goal))
        .accessibilityValue(MacJugView.spokenValue(millilitres: millilitres, goal: goal))
        .onAppear {
            if let move = pose?.move, cue == nil { cue = JugCue(move, then: move == .sleep ? .sleep : nil) }
        }
    }

    @ViewBuilder private var jug: some View {
        if !Self.hasPictures {
            // No model and no pictures (a development run outside the source tree): the flat drawn jug.
            WaterJugView(millilitres: millilitres, goal: goal).padding(height * 0.12)
        } else if let pose, reduceMotion || !Self.drawsLive {
            MacJugPicture(name: pose.rawValue, height: slotHeight)
        } else {
            MacJugView(millilitres: millilitres, goal: goal, height: slotHeight, cue: cue,
                       expression: pose?.expression ?? .open, wavesOnClick: wavesOnClick,
                       shadow: false)
        }
    }

    @MainActor private static let hasPictures = MacJugAssets.picture("JugFill0", dark: false) != nil

    private static var drawsLive: Bool {
        if #available(macOS 15, *) { true } else { false }
    }
}
