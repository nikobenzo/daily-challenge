import SwiftUI

// Design-system components in plain SwiftUI, built on the toy pieces in Toy.swift.
// Components that need AppKit (the slab, fields, the switch) are in Components.swift.

/// The 2 pt rule between two sections of the slab: the slab's edge colour, so it follows the
/// App colour as the edge does.
struct HairlineDivider: View {
    @Environment(\.appColor) private var appColor
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        (appColor?.edge(dark: scheme == .dark) ?? Theme.separator)
            .frame(height: Theme.Size.rule).accessibilityHidden(true)
    }
}

// MARK: Buttons

extension KeyStyle {
    /// The action a screen is about: the accent key, as wide as its row unless told otherwise.
    static func primary(height: CGFloat = Theme.Size.pill, font: Font = Theme.Fonts.pill, expands: Bool = true) -> KeyStyle {
        KeyStyle(look: .accent, height: height, font: font, expands: expands, lip: lip(for: height))
    }

    /// An ordinary action: the ground's colour inside a 2 pt edge (Undo, Export, Cancel…).
    static func plain(height: CGFloat = Theme.Size.pill, ink: Color = Theme.textPrimary, expands: Bool = false) -> KeyStyle {
        KeyStyle(look: .plain.ink(ink), height: height, font: height >= 40 ? Theme.Fonts.pill : Theme.Fonts.link,
                 expands: expands, lip: lip(for: height), padding: height >= 40 ? 16 : 12)
    }

    /// One of a few choices: the pale accent in an accent edge when chosen, else plain.
    static func choice(_ chosen: Bool, height: CGFloat = 34) -> KeyStyle {
        KeyStyle(look: chosen ? .chosen : .plain, height: height, font: Theme.Fonts.link, lip: lip(for: height), padding: 11)
    }

    /// Small keys stand on a shallower lip, or the face would be too thin to read.
    static func lip(for height: CGFloat) -> CGFloat { height >= 40 ? Theme.Size.keyLip : 3 }
}

/// Text link in the accent colour (Create account, Back to sign in…).
struct LinkStyle: ButtonStyle {
    var color: Color = Theme.accentText
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Fonts.link)
            .foregroundStyle(color)
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
            .contentShape(Rectangle())
    }
}

extension View {
    /// The focus state: a 2 pt accent line round the control's own shape, replacing the
    /// system focus ring that custom shapes would otherwise get as a stray rectangle.
    func focusHalo<S: InsettableShape>(_ focused: Bool, shape: S) -> some View {
        overlay {
            if focused {
                shape.strokeBorder(Theme.focus, lineWidth: 2)
                    .background(shape.stroke(Theme.focusHalo, lineWidth: 6))
            }
        }
        .focusEffectDisabled()
    }
}

// MARK: Badges and marks

/// A small flat capsule: Today, a count, the update chip.
struct Badge: View {
    var symbol: String?
    var text: String?
    var fill: Color = Theme.surface
    var foreground: Color = Theme.textPrimary
    var border: Color = .clear
    var height: CGFloat = Theme.Size.badge
    var symbolColor: Color?

    var body: some View {
        HStack(spacing: 5) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(symbolColor ?? foreground)
            }
            if let text { Text(text).font(Theme.Fonts.badge).monospacedDigit() }
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, text == nil ? 0 : 10)
        .frame(minWidth: height, minHeight: height)
        .background(Capsule(style: .circular).fill(fill))
        .overlay(Capsule(style: .circular).strokeBorder(border, lineWidth: Theme.Size.rule))
        .fixedSize()
    }
}

/// A big round stop that is not pressed: the glyph a notice or an auth step wears.
struct HeroIcon: View {
    let symbol: String
    var dot = false

    var body: some View {
        Image(systemName: symbol).font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.onAccent)
            .frame(width: 68, height: 55)
            .background(Ellipse().fill(Theme.accent))
            .padding(.bottom, Theme.Size.stopLip)
            .background(StopShape().fill(Theme.accentLip))
            .overlay(alignment: .topTrailing) {
                if dot {
                    Circle().fill(Theme.flame).frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(Theme.ground, lineWidth: 2))
                        .offset(x: -2, y: 0)
                }
            }
            .accessibilityHidden(true)
    }
}

/// A settings row: fixed icon column, label, trailing control.
struct SettingRow<Trailing: View>: View {
    let symbol: String
    let title: String
    var tint: Color = Theme.textPrimary
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold))
                .frame(width: 24).foregroundStyle(tint == Theme.textPrimary ? Theme.textSecondary : tint)
                .accessibilityHidden(true)
            Text(title).font(Theme.Fonts.rowLabel).foregroundStyle(tint)
                .lineLimit(1).fixedSize()
            Spacer(minLength: 8)
            trailing()
        }
        .frame(minHeight: 46)
    }
}

/// Small caps label with tracking: a stop's name, a section's eyebrow.
struct Eyebrow: View {
    let text: String
    var color: Color = Theme.textSecondary
    var font: Font = Theme.Fonts.eyebrow
    var tracking: CGFloat = Theme.Tracking.eyebrow

    var body: some View {
        Text(text.uppercased()).font(font).tracking(tracking).foregroundStyle(color)
    }
}

/// "Late" beside a carried-over extra's title: small red text, never a pill. Hidden
/// from VoiceOver; the row adds ", late" to its spoken label instead.
struct LateMarker: View {
    var font: Font = Theme.Fonts.caption

    var body: some View {
        Text("Late").font(font).foregroundStyle(Theme.danger)
            .lineLimit(1).fixedSize()
            .accessibilityHidden(true)
    }
}

/// A checkbox as a small key: an empty face in a 2 pt edge, or the accent with a tick. It
/// sinks while the row it belongs to is pressed (`PressingLabelStyle`).
struct CheckFace: View {
    let checked: Bool
    var size: CGFloat = 24
    @Environment(\.toyPressed) private var pressed
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let lip: CGFloat = 3
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        let down = pressed || !isEnabled
        ZStack {
            shape.fill(checked ? Theme.accent : Theme.ground)
            if !checked { shape.strokeBorder(Theme.line, lineWidth: Theme.Size.rule) }
            if checked {
                Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .black)).foregroundStyle(Theme.onAccent)
            }
        }
        .frame(width: size, height: size - lip)
        .offset(y: down ? lip : 0)
        .padding(.bottom, lip)
        .background(alignment: .bottom) {
            shape.fill(down ? .clear : checked ? Theme.accentLip : Theme.line).padding(.top, lip)
        }
        .transaction(value: down) { $0.animation = nil }
        .transaction(value: checked) { $0.animation = nil }
        .accessibilityHidden(true)
    }
}

// MARK: Fields

/// Error text below a field, in the danger colour with the field's exclamation icon.
struct FieldError: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.circle")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.danger)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .accessibilityLabel("Error: \(text)")
    }
}
