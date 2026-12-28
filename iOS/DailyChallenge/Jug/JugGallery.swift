#if DEBUG
import SwiftUI

/// Debug builds only: `-fixture today -jug-gallery` shows the live jug by itself, at any size, with
/// a button for every move and expression, so its API can be looked at without a screen around it
/// (docs/jug-character.md). Release builds do not contain it.
///
/// Launch arguments: `-jug-height <points>` (default 300), `-jug-cue <Move>[,<Then>]` (a move played
/// as the jug appears), `-jug-face <Expression>`, `-jug-look <x>,<y>` (a point in slot widths and
/// heights from the slot's top left: `2,0.5` is to the right of the jug), `-jug-outline` (draws the
/// slot and the area the model is drawn in), `-jug-quiet` (no wave on a tap, no reaction to water).
/// `-fixture-water <ml>`, `-jug-pose <move>:<seconds>` and `-jug-still` (the still picture in place of
/// the model) work as on Today.
struct JugGallery: View {
    static var requested: Bool {
        PhoneFixtures.isFixtureLaunch && ProcessInfo.processInfo.arguments.contains("-jug-gallery")
    }

    @State private var height = Self.number(after: "-jug-height") ?? 300
    @State private var cue = Self.startCue
    @State private var expression = Self.words(after: "-jug-face").first.flatMap(JugExpression.init(rawValue:)) ?? .open
    @State private var look = Self.startLook
    @State private var millilitres = PhoneFixtures.todayWater ?? 2_000
    private let outline = ProcessInfo.processInfo.arguments.contains("-jug-outline")
    private let quiet = ProcessInfo.processInfo.arguments.contains("-jug-quiet")

    var body: some View {
        let layout = JugCharacterView.Layout(height: height)
        VStack(spacing: 12) {
            Spacer(minLength: 0)
            JugCharacterView(millilitres: millilitres, goal: 4_000, height: height, cue: cue, expression: expression,
                             lookAt: look.map { CGPoint(x: $0.x * layout.slot.width, y: $0.y * layout.slot.height) },
                             wavesOnTap: !quiet, reactsToWater: !quiet)
                .background(alignment: .bottom) {
                    if outline {
                        Rectangle().strokeBorder(Brand.outline, lineWidth: 1)
                            .frame(width: layout.view.width, height: layout.view.height)
                    }
                }
                .overlay {
                    if outline { Rectangle().strokeBorder(Brand.detail, lineWidth: 1) }
                }
                .accessibilityIdentifier("jug-gallery-jug")
            Text("\(Int(height)) pt · \(millilitres.formatted()) ml").brandText(.footnote).foregroundStyle(Brand.textSecondary)
                .accessibilityIdentifier("jug-gallery-caption")
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(JugMove.allCases, id: \.self) { move in
                        Button(move.rawValue) { cue = JugCue(move) }.buttonStyle(ChoiceChipStyle(selected: cue?.move == move))
                            .accessibilityIdentifier("jug-move-\(move.rawValue)")
                    }
                }
                .padding(.horizontal, Brand.Metric.margin)
            }
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(JugExpression.allCases, id: \.self) { face in
                        Button(face.rawValue) { expression = face }.buttonStyle(ChoiceChipStyle(selected: expression == face))
                            .accessibilityIdentifier("jug-face-\(face.rawValue)")
                    }
                }
                .padding(.horizontal, Brand.Metric.margin)
            }
            HStack(spacing: 8) {
                ForEach([190, 300, 340], id: \.self) { size in
                    Button("\(size)") { height = CGFloat(size) }.buttonStyle(ChoiceChipStyle(selected: Int(height) == size))
                }
                Button("+ 450") { millilitres += 450 }.buttonStyle(ChoiceChipStyle(selected: false))
                Button("0") { millilitres = 0 }.buttonStyle(ChoiceChipStyle(selected: false))
            }
            HStack(spacing: 8) {
                // Where the eyes look: left, right, up and down of the jug, or about by themselves.
                Button("Left") { look = CGPoint(x: -1, y: 0.4) }.buttonStyle(ChoiceChipStyle(selected: false))
                Button("Right") { look = CGPoint(x: 2, y: 0.4) }.buttonStyle(ChoiceChipStyle(selected: false))
                Button("Up") { look = CGPoint(x: 0.3, y: -1) }.buttonStyle(ChoiceChipStyle(selected: false))
                Button("Down") { look = CGPoint(x: 0.3, y: 2) }.buttonStyle(ChoiceChipStyle(selected: false))
                Button("About") { look = nil }.buttonStyle(ChoiceChipStyle(selected: look == nil))
            }
        }
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Brand.ground.ignoresSafeArea())
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    private static var startCue: JugCue? {
        let moves = words(after: "-jug-cue").compactMap(JugMove.init(rawValue:))
        return moves.first.map { JugCue($0, then: moves.dropFirst().first) }
    }

    private static var startLook: CGPoint? {
        let numbers = words(after: "-jug-look").compactMap(Double.init)
        return numbers.count == 2 ? CGPoint(x: numbers[0], y: numbers[1]) : nil
    }

    private static func words(after flag: String) -> [String] {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return [] }
        return arguments[index + 1].split(separator: ",").map(String.init)
    }

    private static func number(after flag: String) -> CGFloat? {
        words(after: flag).first.flatMap(Double.init).map { CGFloat($0) }
    }
}
#endif
