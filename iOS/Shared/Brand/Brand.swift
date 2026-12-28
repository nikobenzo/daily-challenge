import SwiftUI
import UIKit

/// The "Soft 3D" brand of the iPhone app and its widgets: six colours, Apple system type and flat
/// shapes (docs/brand.md). The app and the widget extension both compile this folder; the Mac app
/// does not, and keeps its own `Theme`.
///
/// Use the roles (`Brand.ground`, `Brand.accent`…), not the palette, so Light and Dark both work.
enum Brand {
    // MARK: Palette (the six colours of the approved direction; docs/brand.md)

    /// The six brand colours. They never change with the appearance; the roles below choose
    /// between them.
    enum Palette {
        /// #101B34: text and pictograms in Light, the ground in Dark.
        static let ink = Color(uiColor: hex(0x101B34))
        /// #123CF0: water, selection, progress and the primary action in Light.
        static let cobalt = Color(uiColor: hex(0x123CF0))
        /// #AACDFF: the same jobs as Cobalt in Dark; the next milestone in Light.
        static let glacier = Color(uiColor: hex(0xAACDFF))
        /// #E8EDF5: unfilled tracks and quiet fills in Light.
        static let mist = Color(uiColor: hex(0xE8EDF5))
        /// #ED3827: boots, the streak flame and small details. Not for text: see `Brand.danger`.
        static let vermilion = Color(uiColor: hex(0xED3827))
        /// #F8F9FC: the ground in Light, text in Dark.
        static let pearl = Color(uiColor: hex(0xF8F9FC))
    }

    // MARK: Roles (Light / Dark)

    /// Each role's two tones as sRGB hex values, Light and Dark. The roles below and the contrast
    /// pairs both read these, so a tone is written once.
    enum Tone {
        typealias Pair = (light: Int, dark: Int)
        static let ground: Pair = (0xF8F9FC, 0x101B34)
        static let surface: Pair = (0xE8EDF5, 0x1D2946)
        static let track: Pair = (0xE8EDF5, 0x3A4868)
        static let separator: Pair = (0xD5DCEA, 0x2E3A58)
        static let inactive: Pair = (0xD5DCEA, 0x2E3A58)
        static let text: Pair = (0x101B34, 0xF8F9FC)
        static let textSecondary: Pair = (0x566080, 0xB4BFD6)
        static let outline: Pair = (0x6B7698, 0x8E9CBD)
        static let accent: Pair = (0x123CF0, 0xAACDFF)
        static let onAccent: Pair = (0xF8F9FC, 0x101B34)
        static let accentSoft: Pair = (0xAACDFF, 0x123CF0)
        static let onAccentSoft: Pair = (0x101B34, 0xF8F9FC)
        static let detail: Pair = (0xED3827, 0xED3827)
        static let danger: Pair = (0xC8281B, 0xFF8D7E)
    }

    /// The screen behind everything: Pearl / Ink.
    static let ground = role(Tone.ground)
    /// A quiet fill for fields, chips and round icon buttons: Mist / a lighter Ink.
    static let surface = role(Tone.surface)
    /// The unfilled part of a ring or bar: Mist / a lighter Ink.
    static let track = role(Tone.track)
    /// Hairlines between rows and sections: Mist, one step deeper so a hairline shows / a lighter Ink.
    static let separator = role(Tone.separator)
    /// A disabled primary pill: a step deeper than `surface`, so it is not taken for a field.
    static let inactive = role(Tone.inactive)
    /// Primary text and pictograms: Ink / Pearl.
    static let text = role(Tone.text)
    /// Supporting text. 5.9:1 on Pearl, 9.2:1 on Ink.
    static let textSecondary = role(Tone.textSecondary)
    /// Outlines of empty controls, chevrons and other quiet glyphs (not text): 4.3:1 / 6.2:1.
    static let outline = role(Tone.outline)
    /// Water, selection, progress, links and the primary action: Cobalt / Glacier.
    static let accent = role(Tone.accent)
    /// Text and glyphs on `accent`: Pearl / Ink.
    static let onAccent = role(Tone.onAccent)
    /// A softer accent fill, such as a completed day: Glacier / Cobalt.
    static let accentSoft = role(Tone.accentSoft)
    /// Text and glyphs on `accentSoft`: Ink / Pearl.
    static let onAccentSoft = role(Tone.onAccentSoft)
    /// The red detail: boots, flame, a missed day's ring. Vermilion in both; glyphs only (3.8:1 / 4.2:1).
    static let detail = role(Tone.detail)
    /// Red that is safe for text: errors, destructive actions, "Late". 5.2:1 on Pearl, 7.4:1 on Ink.
    static let danger = role(Tone.danger)

    /// Every text colour with each fill it is used on, for the contrast test (WCAG AA, 4.5:1).
    static let textPairs: [(name: String, text: Tone.Pair, fill: Tone.Pair)] = [
        ("text on ground", Tone.text, Tone.ground),
        ("text on surface", Tone.text, Tone.surface),
        ("textSecondary on ground", Tone.textSecondary, Tone.ground),
        ("textSecondary on surface", Tone.textSecondary, Tone.surface),
        ("textSecondary on inactive", Tone.textSecondary, Tone.inactive),
        ("accent on ground", Tone.accent, Tone.ground),
        ("accent on surface", Tone.accent, Tone.surface),
        ("onAccent on accent", Tone.onAccent, Tone.accent),
        ("onAccentSoft on accentSoft", Tone.onAccentSoft, Tone.accentSoft),
        ("danger on ground", Tone.danger, Tone.ground),
        ("danger on surface", Tone.danger, Tone.surface),
    ]
    /// Glyph and outline colours with the fill behind them, for the contrast test (3:1 for non-text).
    static let glyphPairs: [(name: String, glyph: Tone.Pair, fill: Tone.Pair)] = [
        ("outline on ground", Tone.outline, Tone.ground),
        ("detail on ground", Tone.detail, Tone.ground),
        ("accent on track", Tone.accent, Tone.track),
    ]

    // MARK: Type (Apple system type; every size follows Dynamic Type)

    /// The type scale. Apply with `.brandText(.title)`, which also sets the tracking.
    enum TextStyle: CaseIterable {
        /// 64 heavy: one word that owns a screen ("Hello.").
        case hero
        /// 44 heavy, tabular: the big count ("3,150"). `MetricText` pairs it with `unit`.
        case number
        /// 24 heavy: the unit on a number's baseline ("ml").
        case unit
        /// 34 heavy: the screen's headline ("Day 12").
        case display
        /// 28 bold: a sheet's or card's title ("Sign in").
        case title
        /// 22 bold: a section's title.
        case title2
        /// 20 bold: row names and button labels.
        case headline
        /// 17 semibold: emphasised running text and small buttons.
        case bodyStrong
        /// 17 medium: running text.
        case body
        /// 15 bold: chips, tab labels, small captions that must stand out.
        case label
        /// 15 medium: supporting notes. Nothing is smaller at the default text size.
        case footnote

        /// Size in points at the default text size.
        var size: CGFloat {
            switch self {
            case .hero: 64
            case .number: 44
            case .unit: 24
            case .display: 34
            case .title: 28
            case .title2: 22
            case .headline: 20
            case .bodyStrong, .body: 17
            case .label, .footnote: 15
            }
        }

        var weight: SwiftUI.Font.Weight {
            switch self {
            case .hero, .number, .unit, .display: .heavy
            case .title, .title2, .headline, .label: .bold
            case .bodyStrong: .semibold
            case .body, .footnote: .medium
            }
        }

        /// The text style whose growth the size follows.
        var relativeTo: SwiftUI.Font.TextStyle {
            switch self {
            case .hero, .number, .display: .largeTitle
            case .title: .title
            case .title2, .unit: .title2
            case .headline: .title3
            case .bodyStrong, .body: .body
            case .label, .footnote: .subheadline
            }
        }

        /// Tracking in points at the default size: tight on the display sizes.
        var tracking: CGFloat {
            switch self {
            case .hero: -2.6
            case .number: -1.4
            case .display: -0.9
            case .title: -0.5
            case .unit, .title2: -0.3
            case .headline: -0.2
            case .bodyStrong, .body, .label, .footnote: 0
            }
        }

        /// The style as a `Font`, where one is needed (a button style, a `Label`). The sizes that
        /// match an Apple text style (34, 28, 22, 20, 17, 15) are that style with the brand's weight;
        /// `hero`, `number` and `unit` have none, so as a plain `Font` they do not grow: prefer
        /// `.brandText(_:)`, which scales all of them.
        var font: SwiftUI.Font {
            switch self {
            case .hero, .number, .unit: .system(size: size, weight: weight)
            case .display: .largeTitle.weight(weight)
            case .title: .title.weight(weight)
            case .title2: .title2.weight(weight)
            case .headline: .title3.weight(weight)
            case .bodyStrong, .body: .body.weight(weight)
            case .label, .footnote: .subheadline.weight(weight)
            }
        }
    }

    /// The fonts by name, for call sites that read better without `TextStyle`.
    enum Font {
        static let display = TextStyle.display.font
        static let title = TextStyle.title.font
        static let title2 = TextStyle.title2.font
        static let headline = TextStyle.headline.font
        static let bodyStrong = TextStyle.bodyStrong.font
        static let body = TextStyle.body.font
        static let label = TextStyle.label.font
        static let footnote = TextStyle.footnote.font
    }

    // MARK: Shape (flat: no gradients, no glass, no shadows except under the jug)

    enum Metric {
        /// Screen margin left and right.
        static let margin: CGFloat = 20
        /// Space between a screen's sections.
        static let sectionGap: CGFloat = 24
        /// Space inside a section, between its parts.
        static let gap: CGFloat = 12
        /// A row's least height (a full touch target with room).
        static let row: CGFloat = 56
        /// Pill heights: `compact` for a pill among other content, `regular` for a screen's
        /// action, `large` for the one action a screen is about.
        static let pillCompact: CGFloat = 44
        static let pill: CGFloat = 50
        static let pillLarge: CGFloat = 58
        /// A text field's least height.
        static let field: CGFloat = 52
        /// Hairlines and outlines.
        static let hairline: CGFloat = 1
        static let stroke: CGFloat = 1.5
        /// The trailing state mark of a goal row, and a progress ring's default diameter.
        static let stateMark: CGFloat = 32
        static let ring: CGFloat = 52
        static let ringStroke: CGFloat = 5
        /// A flat progress bar's thickness.
        static let bar: CGFloat = 10
        /// A goal pictogram's box at the default text size.
        static let pictogram: CGFloat = 28
    }

    enum Motion {
        static let quick = Animation.easeInOut(duration: 0.2)
        static let progress = Animation.easeInOut(duration: 0.35)
        static let band = Animation.easeOut(duration: 0.4)
    }

    // MARK: Helpers

    static func hex(_ value: Int, alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: alpha)
    }

    /// One colour that resolves against the drawing appearance, so the app's own Appearance
    /// setting, sheets, widgets and in-process renders all pick the matching tone.
    static func role(light: Int, dark: Int) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? hex(dark) : hex(light) })
    }

    static func role(_ tone: Tone.Pair) -> Color { role(light: tone.light, dark: tone.dark) }

    /// WCAG relative luminance of an sRGB hex colour.
    static func luminance(_ value: Int) -> Double {
        func channel(_ byte: Int) -> Double {
            let c = Double(byte) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel((value >> 16) & 0xFF) + 0.7152 * channel((value >> 8) & 0xFF) + 0.0722 * channel(value & 0xFF)
    }

    /// WCAG contrast ratio of two sRGB hex colours.
    static func contrast(_ first: Int, _ second: Int) -> Double {
        let a = luminance(first), b = luminance(second)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

// MARK: Text

/// Sets a brand text style: the font at its Dynamic Type size, and its tracking.
private struct BrandTextModifier: ViewModifier {
    let style: Brand.TextStyle
    @ScaledMetric private var size: CGFloat

    init(style: Brand.TextStyle) {
        self.style = style
        _size = ScaledMetric(wrappedValue: style.size, relativeTo: style.relativeTo)
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: style.weight)).tracking(style.tracking)
    }
}

extension View {
    /// The brand's font and tracking for `style`, scaled with Dynamic Type (and with any
    /// `dynamicTypeSize` limit above it, which is what a widget needs).
    func brandText(_ style: Brand.TextStyle) -> some View {
        modifier(BrandTextModifier(style: style))
    }
}

/// A big changing count with its unit smaller on the same baseline: "3,150 ml". Tabular figures,
/// so the digits do not shift as it counts.
struct MetricText: View {
    let value: String
    var unit: String?
    var style: Brand.TextStyle = .number
    var unitStyle: Brand.TextStyle = .unit
    var color: Color = Brand.text

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(value).brandText(style).monospacedDigit()
            if let unit { Text(unit).brandText(unitStyle) }
        }
        .foregroundStyle(color)
        .lineLimit(1)
    }
}
