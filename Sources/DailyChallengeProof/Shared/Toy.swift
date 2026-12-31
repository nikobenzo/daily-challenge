import SwiftUI

// The toy pieces every screen is built from (docs/design-system.md): solid keys and round
// stops that sink when pressed, and the one ring that breathes round the next action.
// Colours come from Theme; nothing here casts a shadow or draws a gradient.

// MARK: Looks

/// What a key or a stop is made of: its face, the lip under it, an optional edge, and the
/// colour of what is written on it.
struct ToyLook: Equatable {
    var face: Color
    var lip: Color
    var ink: Color
    var edge: Color?

    /// Done, selected, or the action a screen is about.
    static let accent = ToyLook(face: Theme.accent, lip: Theme.accentLip, ink: Theme.onAccent)
    /// An ordinary action: the ground's own colour inside a 2 pt edge.
    static let plain = ToyLook(face: Theme.ground, lip: Theme.line, ink: Theme.textPrimary, edge: Theme.line)
    /// Not yet earned, but pressable: an open goal, a quiet round key.
    static let grey = ToyLook(face: Theme.grey, lip: Theme.greyLip, ink: Theme.greyInk)
    /// One of a few choices, chosen: the pale accent inside an accent edge.
    static let chosen = ToyLook(face: Theme.tint, lip: Theme.accent, ink: Theme.accent, edge: Theme.accent)
    /// A missed goal: grey as anything unearned, marked in red.
    static let missed = ToyLook(face: Theme.grey, lip: Theme.greyLip, ink: Theme.flame)
    /// Locked or disabled: flat grey, already down.
    static let locked = ToyLook(face: Theme.grey, lip: .clear, ink: Theme.greyInk)

    func ink(_ color: Color) -> ToyLook {
        var copy = self
        copy.ink = color
        return copy
    }
}

// MARK: Keys

/// A solid key: a flat face on a hard lip. Pressing sinks the face by the lip's depth within
/// one frame and the bottom edge never moves; a disabled key is flat grey and already down.
/// `height` is the whole key, lip included, so a row of keys keeps its height when one sinks.
struct KeyStyle: ButtonStyle {
    var look = ToyLook.accent
    var height: CGFloat = Theme.Size.pill
    var font: Font = Theme.Fonts.pill
    var expands = false
    var lip: CGFloat = Theme.Size.keyLip
    var radius: CGFloat = Theme.Size.keyRadius
    var padding: CGFloat = 16
    /// A key that shows a state rather than offers an action (a past day's marks) stays in
    /// its colours while disabled: flat and down, but not greyed out.
    var keepsLookWhenDisabled = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        let face = height - lip
        // Never half the height: macOS 27 draws continuous corners at that radius flattened.
        let shape = RoundedRectangle(cornerRadius: min(radius, face * 0.36), style: .continuous)
        let down = configuration.isPressed || !isEnabled
        let look = isEnabled || keepsLookWhenDisabled ? look : .locked
        configuration.label
            .font(font)
            .foregroundStyle(look.ink)
            .lineLimit(1)
            .padding(.horizontal, padding)
            .frame(maxWidth: expands ? .infinity : nil)
            .frame(height: face)
            .background {
                shape.fill(look.face)
                if let edge = look.edge, isEnabled || keepsLookWhenDisabled { shape.strokeBorder(edge, lineWidth: Theme.Size.rule) }
            }
            .focusHalo(isFocused, shape: shape)
            .offset(y: down ? lip : 0)
            .padding(.bottom, lip)
            .background(alignment: .bottom) { shape.fill(down ? .clear : look.lip).padding(.top, lip) }
            .contentShape(Rectangle())
            .transaction(value: down) { $0.animation = nil }
            .pressFeedback(configuration.isPressed)
    }
}

/// A round key: an ellipse on its lip, for one glyph (undo, more, a chevron). `size` is the
/// key's width and its whole height. Callers add help and an accessibility label.
struct RoundKeyStyle: ButtonStyle {
    var look = ToyLook.grey
    var size: CGFloat = Theme.Size.pill
    var lip: CGFloat?
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        let lip = lip ?? (size >= 36 ? Theme.Size.keyLip : size >= 28 ? 3 : 2)
        let down = configuration.isPressed || !isEnabled
        let look = isEnabled ? look : .locked
        configuration.label
            .font(.system(size: size * 0.38, weight: .bold))
            .foregroundStyle(look.ink)
            .frame(width: size, height: size - lip)
            .background {
                Ellipse().fill(look.face)
                if let edge = look.edge, isEnabled { Ellipse().strokeBorder(edge, lineWidth: Theme.Size.rule) }
            }
            .focusHalo(isFocused, shape: Ellipse())
            .offset(y: down ? lip : 0)
            .padding(.bottom, lip)
            .background { if !down { StopShape(lip: lip).fill(look.lip) } }
            .contentShape(StopShape(lip: lip))
            .transaction(value: down) { $0.animation = nil }
            .pressFeedback(configuration.isPressed)
    }
}

/// A round stop: a 58 × 47 ellipse on an 8 pt lip. A done stop carries a diagonal gloss band;
/// an open one is grey. Today on the Journey path stands inside the breathing ring
/// (`PulseRing`); nothing on Today pulses.
struct StopStyle: ButtonStyle {
    var look = ToyLook.grey
    var glossy = false
    var face: CGSize = Theme.Size.stop
    var lip: CGFloat = Theme.Size.stopLip

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: face.width, height: face.height)
            .modifier(StopFace(look: look, glossy: glossy, lip: lip))
            .environment(\.toyPressed, configuration.isPressed)
            .contentShape(StopShape(lip: lip))
            .pressFeedback(configuration.isPressed, strong: true)
    }
}

/// A button whose label draws its own toy piece beside something that stays still (a stop
/// over its name, a checkbox before its title). The piece reads the press from the
/// environment and sinks alone.
struct PressingLabelStyle: ButtonStyle {
    var strong = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.toyPressed, configuration.isPressed)
            .contentShape(Rectangle())
            .pressFeedback(configuration.isPressed, strong: strong)
    }
}

/// A button that is only its label: nothing sinks, dims or highlights. For flat things that
/// are pressed to go somewhere (a day in the week strip, a calendar's day).
struct StillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle())
    }
}

private struct ToyPressedKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Whether the button this piece belongs to is held down (`PressingLabelStyle`).
    var toyPressed: Bool {
        get { self[ToyPressedKey.self] }
        set { self[ToyPressedKey.self] = newValue }
    }
}

/// Stands a glyph of the face's size on a round stop: the ellipse, its gloss when done and
/// the lip under it. It sinks while its button is pressed and the bottom edge stays.
struct StopFace: ViewModifier {
    var look = ToyLook.grey
    var glossy = false
    var lip: CGFloat = Theme.Size.stopLip
    @Environment(\.toyPressed) private var pressed
    @Environment(\.isFocused) private var isFocused

    func body(content: Content) -> some View {
        content
            .foregroundStyle(look.ink)
            .background {
                Ellipse().fill(look.face)
                if glossy { StopGloss().padding(.horizontal, 6).padding(.vertical, 5) }
            }
            .focusHalo(isFocused, shape: Ellipse())
            .offset(y: pressed ? lip : 0)
            .padding(.bottom, lip)
            .background { if !pressed { StopShape(lip: lip).fill(look.lip) } }
            .transaction(value: pressed) { $0.animation = nil }
    }
}

/// The two diagonal bands of light on a finished stop.
struct StopGloss: View {
    var body: some View {
        GeometryReader { proxy in
            let side = max(proxy.size.width, proxy.size.height) * 1.6
            HStack(spacing: proxy.size.width * 0.12) {
                Rectangle().frame(width: proxy.size.width * 0.32)
                Rectangle().frame(width: proxy.size.width * 0.14)
            }
            .foregroundStyle(.white.opacity(0.26))
            .frame(height: side)
            .rotationEffect(.degrees(45))
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipShape(Ellipse())
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// The click a pressed key gives on a trackpad that can: on the way down only.
    func pressFeedback(_ pressed: Bool, strong: Bool = false) -> some View {
        sensoryFeedback(strong ? .levelChange : .alignment, trigger: pressed) { _, now in now }
    }
}

// MARK: Silhouettes

/// The silhouette of a round stop: an ellipse extruded downwards by its lip, grown evenly by
/// `outset`. It starts at top centre and runs clockwise, so `trim` cuts it into ring segments.
struct StopShape: Shape {
    var outset: CGFloat = 0
    var lip: CGFloat = Theme.Size.stopLip
    var animatableData: CGFloat {
        get { outset }
        set { outset = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let a = rect.width / 2 + outset, b = (rect.height - lip) / 2 + outset
        let x = rect.midX, top = rect.midY - lip / 2, bottom = rect.midY + lip / 2
        let k: CGFloat = 0.5523 // cubic approximation of a quarter ellipse
        var p = Path()
        p.move(to: CGPoint(x: x, y: top - b))
        p.addCurve(to: CGPoint(x: x + a, y: top), control1: CGPoint(x: x + a * k, y: top - b), control2: CGPoint(x: x + a, y: top - b * k))
        p.addLine(to: CGPoint(x: x + a, y: bottom))
        p.addCurve(to: CGPoint(x: x, y: bottom + b), control1: CGPoint(x: x + a, y: bottom + b * k), control2: CGPoint(x: x + a * k, y: bottom + b))
        p.addCurve(to: CGPoint(x: x - a, y: bottom), control1: CGPoint(x: x - a * k, y: bottom + b), control2: CGPoint(x: x - a, y: bottom + b * k))
        p.addLine(to: CGPoint(x: x - a, y: top))
        p.addCurve(to: CGPoint(x: x, y: top - b), control1: CGPoint(x: x - a, y: top - b * k), control2: CGPoint(x: x - a * k, y: top - b))
        p.closeSubpath()
        return p
    }
}

/// The silhouette of a key, lip included: a rounded rectangle grown evenly by `outset`, from
/// top centre clockwise.
struct KeyShape: Shape {
    var outset: CGFloat = 0
    var radius: CGFloat = Theme.Size.keyRadius
    var animatableData: CGFloat {
        get { outset }
        set { outset = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: -outset, dy: -outset)
        let r = min(radius + outset, min(box.width, box.height) / 2)
        var p = Path()
        p.move(to: CGPoint(x: box.midX, y: box.minY))
        p.addLine(to: CGPoint(x: box.maxX - r, y: box.minY))
        p.addArc(center: CGPoint(x: box.maxX - r, y: box.minY + r), radius: r, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: box.maxX, y: box.maxY - r))
        p.addArc(center: CGPoint(x: box.maxX - r, y: box.maxY - r), radius: r, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: box.minX + r, y: box.maxY))
        p.addArc(center: CGPoint(x: box.minX + r, y: box.maxY - r), radius: r, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: box.minX, y: box.minY + r))
        p.addArc(center: CGPoint(x: box.minX + r, y: box.minY + r), radius: r, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

// MARK: The one pulse

/// The segmented ring round a screen's next action. Put it behind exactly one control.
///
/// It is the control's own silhouette, and only the gap between the two moves: the stroke and
/// the segments keep their size, and the control itself stays still. Brightness runs on its
/// own clock, flashing up as the ring leaves and dimming slowly while it is still wide open.
/// With Reduce Motion, and whenever the popup cannot be seen, it stands open and still.
struct PulseRing: View {
    enum Outline: Equatable {
        case stop(lip: CGFloat)
        case key(radius: CGFloat)
    }

    var outline = Outline.stop(lip: Theme.Size.stopLip)
    var done: Int
    var of: Int
    var color: Color = Theme.accent
    @Environment(\.trackerReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.trackerPopupVisible) private var visible

    nonisolated static let lineWidth: CGFloat = 6
    /// Closed, the ring tucks under the control's edge so no seam shows.
    nonisolated static let closed: CGFloat = -0.75
    nonisolated static let open: CGFloat = 6.5
    /// How far the ring reaches outside the control at its widest.
    nonisolated static let reach: CGFloat = 12.5

    struct Breath: Sendable {
        var gap: CGFloat = -0.75
        var strength = 0.65
    }
    private static let out = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.15, y: 0.06), endControlPoint: UnitPoint(x: 0.22, y: 1))
    private static let back = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.78, y: 0), endControlPoint: UnitPoint(x: 0.85, y: 0.94))

    var body: some View {
        Group {
            if (reduceMotionOverride ?? systemReduceMotion) || !visible {
                PulseSegments(outline: outline, color: color, done: done, of: of, gap: Self.open, strength: 1)
            } else {
                Color.clear.keyframeAnimator(initialValue: Breath(), repeating: true) { [outline, color, done, of] _, breath in
                    PulseSegments(outline: outline, color: color, done: done, of: of, gap: breath.gap, strength: breath.strength)
                } keyframes: { _ in
                    KeyframeTrack(\.gap) {
                        LinearKeyframe(Self.open, duration: 1, timingCurve: Self.out)
                        LinearKeyframe(Self.closed, duration: 1, timingCurve: Self.back)
                    }
                    KeyframeTrack(\.strength) {
                        LinearKeyframe(1, duration: 0.5, timingCurve: .easeOut)
                        LinearKeyframe(0.65, duration: 1.5)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PulseSegments: View {
    let outline: PulseRing.Outline, color: Color, done: Int, of: Int, gap: CGFloat, strength: Double
    nonisolated init(outline: PulseRing.Outline, color: Color, done: Int, of: Int, gap: CGFloat, strength: Double) {
        (self.outline, self.color, self.done, self.of, self.gap, self.strength) = (outline, color, done, of, gap, strength)
    }

    var body: some View {
        GeometryReader { proxy in
            let count = max(1, of)
            let step = 1 / Double(count)
            // Six clear points between the round caps of two segments, whatever the outline's length.
            let around = 2 * (proxy.size.width + proxy.size.height)
            let space = count > 1 ? Double((6 + PulseRing.lineWidth) / 2 / max(around, 1)) : 0
            ZStack {
                ForEach(0..<count, id: \.self) { index in
                    shape
                        .trim(from: Double(index) * step + space, to: Double(index + 1) * step - space)
                        .stroke(index < done ? color : Theme.greyLip,
                                style: StrokeStyle(lineWidth: PulseRing.lineWidth, lineCap: .round))
                }
            }
            .compositingGroup()
            .opacity(strength)
        }
    }

    private var shape: AnyShape {
        let outset = gap + PulseRing.lineWidth / 2
        switch outline {
        case .stop(let lip): return AnyShape(StopShape(outset: outset, lip: lip))
        case .key(let radius): return AnyShape(KeyShape(outset: outset, radius: radius))
        }
    }
}

// MARK: Bars and ground

/// A progress bar drawn as a tube: a lighter line along the top of the filled part.
struct TubeBar: View {
    /// 0...1.
    var value: Double
    var height: CGFloat = 14

    var body: some View {
        GeometryReader { proxy in
            let width = max(height, proxy.size.width * min(1, max(0, value)))
            ZStack(alignment: .leading) {
                Capsule(style: .circular).fill(Theme.grey)
                if value > 0 {
                    Capsule(style: .circular).fill(Theme.accent)
                        .overlay(alignment: .top) {
                            Capsule(style: .circular).fill(.white.opacity(0.3))
                                .frame(height: 3).padding(.horizontal, height / 2).padding(.top, 3)
                        }
                        .frame(width: width)
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// The flat grey ellipse a character stands on. Never a shadow.
struct ToyFloor: View {
    var width: CGFloat = 104

    var body: some View {
        Ellipse().fill(Theme.grey).frame(width: width, height: width * 0.145)
            .accessibilityHidden(true)
    }
}
