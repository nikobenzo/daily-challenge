import SwiftUI

// A tip explains one row of settings. Its key, a "?" or an "i", opens a bubble inside the
// popup: a flat face on the 2 pt edge every field has, with a small arrow that points at the
// key that was pressed, wherever in its row that key stands. The bubble keeps inside the room
// it is shown in and opens towards the larger half of it. A press anywhere, Escape, or the
// popup closing puts it away. `View.tips()` makes a room; the keys inside it need nothing else.

/// What a tip says.
struct Tip: Equatable {
    /// Tells this tip's key from every other key in the room.
    let id: String
    let title: String
    let notes: [String]

    /// All of it in one run, for VoiceOver.
    var spoken: String { ([title + "."] + notes).joined(separator: " ") }
}

/// Which tip is open in a room: one at a time.
@MainActor @Observable final class TipDesk {
    var open: String?

    func toggle(_ tip: Tip) { open = open == tip.id ? nil : tip.id }
}

/// The open tip and where its key stands.
struct OpenTip {
    let tip: Tip
    let key: Anchor<CGRect>

    struct Key: PreferenceKey {
        static var defaultValue: OpenTip? { nil }
        static func reduce(value: inout OpenTip?, nextValue: () -> OpenTip?) { value = nextValue() ?? value }
    }
}

// MARK: Keys

/// A tip's key as a glyph: the place the bubble's arrow points at. It fills with the accent
/// while its tip is open. Where the whole row is the button, put the mark in the row and call
/// `TipDesk.toggle`; `TipKey` is the mark as a button of its own.
struct TipMark: View {
    let tip: Tip
    var symbol = "questionmark.circle"
    var size: CGFloat = 15
    @Environment(TipDesk.self) private var desk: TipDesk?

    var body: some View {
        let open = desk?.open == tip.id
        Image(systemName: open ? symbol + ".fill" : symbol)
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(open ? Theme.accent : Theme.textSecondary)
            .anchorPreference(key: OpenTip.Key.self, value: .bounds) { open ? OpenTip(tip: tip, key: $0) : nil }
            .accessibilityHidden(true)
    }
}

/// A tip's key on its own, beside a row's title. `label` names it for VoiceOver and its tooltip.
struct TipKey: View {
    let tip: Tip
    var symbol = "questionmark.circle"
    var size: CGFloat = 15
    let label: String
    @Environment(TipDesk.self) private var desk: TipDesk?

    var body: some View {
        Button { desk?.toggle(tip) } label: { TipMark(tip: tip, symbol: symbol, size: size) }
            .buttonStyle(TipKeyStyle())
            .help(label)
            .accessibilityLabel(label)
            .accessibilityHint(tip.notes.joined(separator: " "))
            .accessibilityValue(desk?.open == tip.id ? "Shown" : "")
    }
}

/// The glyph alone, with a press area a finger's width wider than it and the design's focus line.
private struct TipKeyStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .padding(7)
            .focusHalo(isFocused, shape: Circle())
            .contentShape(Circle())
            .padding(-7)
            .transaction(value: configuration.isPressed) { $0.animation = nil }
    }
}

// MARK: The room

extension View {
    /// Makes this view a room for tips: the keys inside it open their bubbles over it.
    func tips() -> some View { modifier(TipRoom()) }
}

private struct TipRoom: ViewModifier {
    @State private var desk = TipDesk()
    @Environment(\.trackerPopupVisible) private var popupVisible

    func body(content: Content) -> some View {
        content
            .environment(desk)
            .overlayPreferenceValue(OpenTip.Key.self) { open in
                GeometryReader { proxy in
                    if let open {
                        let key = proxy[open.key]
                        ZStack(alignment: .topLeading) {
                            // A press anywhere puts the tip away and goes no further.
                            Color.clear.contentShape(Rectangle())
                                .onTapGesture { desk.open = nil }
                                .accessibilityHidden(true)
                            if CGRect(origin: .zero, size: proxy.size).contains(CGPoint(x: key.midX, y: key.midY)) {
                                TipBubble(tip: open.tip, place: TipPlace(key: key, room: proxy.size))
                            } else {
                                // Its key was scrolled out of the room: the tip goes with it.
                                Color.clear.onAppear { desk.open = nil }
                            }
                            // Escape closes the tip before it closes the popup.
                            Button("Close") { desk.open = nil }
                                .keyboardShortcut(.cancelAction)
                                .buttonStyle(.plain).frame(width: 0, height: 0).opacity(0)
                                .accessibilityHidden(true)
                        }
                    }
                }
            }
            .onChange(of: popupVisible) { _, visible in
                if !visible { desk.open = nil }
            }
            // Only the popup probe and the interface tests post this; it does what the key does.
            .onReceive(NotificationCenter.default.publisher(for: PopupProbe.toggleTip)) { note in
                guard let id = note.object as? String else { return }
                desk.open = desk.open == id ? nil : id
            }
    }
}

/// Where a bubble stands for a key in a room. All in the room's own points.
struct TipPlace: Equatable {
    static let width: CGFloat = 300
    /// The least distance between the bubble and the room's sides.
    static let margin: CGFloat = 8
    /// Between the key and the arrow's tip.
    static let gap: CGFloat = 3
    static let arrow = CGSize(width: 14, height: 7)
    static let radius = Theme.Size.keyRadius

    let room: CGSize
    let width: CGFloat
    /// The bubble stands above its key, with the arrow underneath, when the key is in the
    /// lower half of the room; below it otherwise.
    let above: Bool
    /// The bubble's leading edge.
    let x: CGFloat
    /// The arrow's tip, measured from the bubble's leading edge: over the middle of the key,
    /// as far as the bubble's round corners allow.
    let arrowX: CGFloat
    /// The arrow's tip, down the room.
    let tipY: CGFloat

    init(key: CGRect, room: CGSize) {
        self.room = room
        width = min(Self.width, max(0, room.width - 2 * Self.margin))
        above = key.midY > room.height / 2
        x = max(Self.margin, min(key.midX - width / 2, room.width - Self.margin - width))
        let corner = Self.radius + Self.arrow.width / 2
        arrowX = max(corner, min(key.midX - x, width - corner))
        tipY = above ? key.minY - Self.gap : key.maxY + Self.gap
    }

    /// The top of a bubble `height` tall, arrow included: its arrow touches the key's gap
    /// unless that would push the bubble out of the room.
    func top(height: CGFloat) -> CGFloat {
        let wanted = above ? tipY - height : tipY
        return max(Self.margin, min(wanted, room.height - Self.margin - height))
    }
}

/// The bubble: the tip's title and notes on a field's face and edge, with its arrow.
struct TipBubble: View {
    let tip: Tip
    let place: TipPlace

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tip.title).font(Theme.Fonts.appName)
            ForEach(tip.notes, id: \.self) { Text($0) }
        }
        .font(Theme.Fonts.caption)
        .foregroundStyle(Theme.textPrimary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(width: place.width, alignment: .leading)
        .padding(place.above ? .bottom : .top, TipPlace.arrow.height)
        .background {
            TipShape(arrowX: place.arrowX, above: place.above).fill(Theme.line)
            TipShape(arrowX: place.arrowX, above: place.above, inset: Theme.Size.rule).fill(Theme.fieldFill)
        }
        // The bubble is not a control: a press on it only keeps it open.
        .contentShape(Rectangle())
        .onTapGesture {}
        .alignmentGuide(.leading) { _ in -place.x }
        .alignmentGuide(.top) { -place.top(height: $0.height) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tip.spoken)
        .accessibilityAddTraits(.isStaticText)
        .onAppear { AccessibilityNotification.Announcement(tip.spoken).post() }
    }
}

/// A rounded box with a small arrow on its bottom edge (`above`: the bubble is above its key)
/// or its top edge. `inset` draws the same outline that far inside, so two fills make an even edge.
struct TipShape: Shape {
    /// The arrow's tip, from the shape's leading edge.
    var arrowX: CGFloat
    var above: Bool
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let half = TipPlace.arrow.width / 2, tall = TipPlace.arrow.height
        let box = CGRect(x: rect.minX, y: above ? rect.minY : rect.minY + tall, width: rect.width, height: rect.height - tall)
            .insetBy(dx: inset, dy: inset)
        guard box.width > 0, box.height > 0 else { return Path() }
        // The arrow's sides move in by `inset` too, square to themselves.
        let slant = (half * half + tall * tall).squareRoot()
        let insetHalf = half - inset * (slant - half) / tall
        let insetTall = tall + inset - inset * slant / half
        // Its foot stands a little inside the box, so the two join without a seam.
        let foot: CGFloat = 2
        let footHalf = insetHalf * (insetTall + foot) / insetTall
        let edge = above ? box.maxY : box.minY, direction: CGFloat = above ? 1 : -1
        let x = rect.minX + arrowX
        var arrow = Path()
        arrow.move(to: CGPoint(x: x - footHalf, y: edge - direction * foot))
        arrow.addArc(tangent1End: CGPoint(x: x, y: edge + direction * insetTall),
                     tangent2End: CGPoint(x: x + footHalf, y: edge - direction * foot),
                     radius: max(0.5, 2 - inset / 2))
        arrow.addLine(to: CGPoint(x: x + footHalf, y: edge - direction * foot))
        arrow.closeSubpath()
        return RoundedRectangle(cornerRadius: max(0, TipPlace.radius - inset), style: .continuous).path(in: box).union(arrow)
    }
}
