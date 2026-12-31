import AppKit
import SwiftUI

/// The Mac's design tokens (docs/design-system.md): a toy on a still stage.
///
/// The colours are the brand's six (docs/brand.md), the same ones the iPhone wears. Every
/// token is one dynamic colour that resolves against the drawing appearance, so the
/// device-local Appearance setting (System / Light / Dark), popovers and in-process
/// renders all pick the matching palette without extra plumbing.
///
/// Depth is never a shadow or a gradient: a control is a flat face on a hard lip of its own
/// hue at 80% brightness (`accentLip`, `greyLip`). Colour means done or the next action;
/// everything not yet earned is `grey`.
enum Theme {
    // MARK: Palette

    /// The brand's six colours. They never change with the appearance; screens use the roles below.
    enum Palette {
        static let ink = hex(0x101B34)
        static let cobalt = hex(0x123CF0)
        static let glacier = hex(0xAACDFF)
        static let mist = hex(0xE8EDF5)
        static let vermilion = hex(0xED3827)
        static let pearl = hex(0xF8F9FC)
    }

    // MARK: Stage

    /// The slab every screen stands on, popovers and the welcome window too.
    static let ground = color(dark: Palette.ink, light: Palette.pearl)
    /// A quiet fill on the ground: chips, a segmented track, a value's capsule.
    static let surface = color(dark: hex(0x1D2946), light: Palette.mist)
    /// The 2 pt rules between sections and the slab's edge.
    static let separator = color(dark: hex(0x2E3A58), light: hex(0xD5DCEA))
    /// The slab's own lip: the panel is a solid object too.
    static let slabLip = color(dark: hex(0x070D1C), light: hex(0xC4CBD8))
    /// The one soft shadow: it lifts the slab off whatever desktop is behind it.
    static let slabShadow = color(dark: rgba(0, 0, 0, 0.42), light: rgba(16, 27, 52, 0.20))

    // MARK: Toy

    /// Done, selected and the next action: Cobalt, Glacier in Dark.
    static let accent = color(dark: Palette.glacier, light: Palette.cobalt)
    /// The accent's lip: the same hue at 80% brightness.
    static let accentLip = color(dark: hex(0x88A4CC), light: hex(0x0E30C0))
    /// Text and glyphs on an accent face (7.2:1 in Light, 10.5:1 in Dark).
    static let onAccent = color(dark: Palette.ink, light: Palette.pearl)
    /// A pale accent fill: the selected tab, a chosen key.
    static let tint = color(dark: hex(0x1B2C5E), light: hex(0xE3ECFF))
    /// The brand's second blue: the walked part of the Journey path.
    static let soft = color(dark: Palette.cobalt, light: Palette.glacier)
    /// Not yet earned: an open goal, a day to come, a locked badge, a disabled key.
    static let grey = color(dark: hex(0x2E3A58), light: Palette.mist)
    static let greyLip = color(dark: hex(0x252E46), light: hex(0xBABEC4))
    /// A glyph on a grey face (3.8:1 and 4.1:1; glyphs only, never running text).
    static let greyInk = color(dark: hex(0x8E9CBD), light: hex(0x6B7698))
    /// The edge and lip of a plain key, an empty checkbox and a field.
    static let line = color(dark: hex(0x3A4868), light: hex(0xBCC3CF))
    /// The streak's flame and a missed mark. Glyphs only: 3.8:1 on Pearl.
    static let flame = Color(nsColor: Palette.vermilion)
    static let flameLip = Color(nsColor: hex(0xBE2D1F))

    // MARK: Text

    static let textPrimary = color(dark: Palette.pearl, light: Palette.ink)
    static let textSecondary = color(dark: hex(0xB4BFD6), light: hex(0x566080))
    /// The quietest text that still reads (4.9:1 and 6.2:1).
    static let textTertiary = color(dark: hex(0x8E9CBD), light: hex(0x626D8E))
    /// Text on the selected calendar disc, which is the text-primary colour.
    static let textInverse = color(dark: Palette.ink, light: Palette.pearl)
    /// A day that cannot be chosen: before the start, or still to come.
    static let futureDay = color(dark: hex(0x5A6788), light: hex(0xA9B2C6))
    /// Red text: errors, delete, "Late" (5.6:1 and 7.6:1).
    static let danger = color(dark: hex(0xFF8D7E), light: hex(0xC8281B))
    static let dangerTint = color(dark: rgba(237, 56, 39, 0.20), light: rgba(237, 56, 39, 0.10))

    // MARK: Roles kept by name

    // The brand has no green and no amber: done is the accent, trouble is red.
    static let done = accent
    static let doneText = accent
    static let doneTint = tint
    static let onDone = onAccent
    static let water = accent
    static let accentText = accent
    static let accentTint = tint
    static let dangerRing = flame
    static let hairline = separator
    static let controlFill = surface
    static let ringTrack = color(dark: hex(0x3A4868), light: Palette.mist)
    /// A field's face: lighter than the ground in Light, lifted off it in Dark.
    static let fieldFill = color(dark: hex(0x1D2946), light: hex(0xFFFFFF))
    static let focus = accent
    static let focusHalo = color(dark: rgba(170, 205, 255, 0.28), light: rgba(18, 60, 240, 0.18))

    // The flat jug (JugDrawing), which stands in where the 3D jug cannot be drawn.
    static let jugTop = color(dark: hex(0xAACDFF), light: hex(0x4A6BFF))
    static let jugBottom = color(dark: hex(0x6E9BFF), light: Palette.cobalt)
    static let jugOutline = color(dark: hex(0xB4BFD6), light: hex(0x6B7698))
    static let jugGlass = color(dark: rgba(255, 255, 255, 0.10), light: rgba(255, 255, 255, 0.6))
    static var jugGradient: LinearGradient {
        LinearGradient(colors: [jugTop, jugBottom], startPoint: .top, endPoint: .bottom)
    }

    // MARK: Type (SF Pro; rounded for counts)

    enum Fonts {
        /// The day's water: the one number that owns Today.
        static let count = Font.system(size: 44, weight: .heavy, design: .rounded)
        static let countUnit = Font.system(size: 20, weight: .heavy, design: .rounded)
        /// "Day 12", "Journey", a scene's headline.
        static let display = Font.system(size: 26, weight: .heavy)
        static let hero = Font.system(size: 32, weight: .heavy, design: .rounded)
        static let screenTitle = Font.system(size: 24, weight: .heavy)
        static let streak = Font.system(size: 22, weight: .heavy, design: .rounded)
        static let appName = Font.system(size: 16, weight: .bold)
        static let rowLabel = Font.system(size: 15, weight: .semibold)
        /// A key's label.
        static let pill = Font.system(size: 15, weight: .bold)
        static let field = Font.system(size: 14, weight: .medium)
        static let link = Font.system(size: 13, weight: .bold)
        static let caption = Font.system(size: 12, weight: .semibold)
        static let badge = Font.system(size: 12, weight: .bold)
        static let ringLabel = Font.system(size: 10, weight: .heavy)
        static let eyebrow = Font.system(size: 11, weight: .heavy)
    }

    /// Tracking in points for the sizes above (em × size).
    enum Tracking {
        static let count: CGFloat = -1.3
        static let display: CGFloat = -0.5
        static let hero: CGFloat = -0.96
        static let screenTitle: CGFloat = -0.48
        static let appName: CGFloat = -0.16
        static let ringLabel: CGFloat = 0.7
        static let eyebrow: CGFloat = 0.9
    }

    // MARK: Spacing, radii and sizes

    enum Space {
        static let xxs: CGFloat = 4, xs: CGFloat = 8, s: CGFloat = 12, m: CGFloat = 16
        static let l: CGFloat = 20, xl: CGFloat = 24, xxl: CGFloat = 30
    }

    enum Size {
        static let panelWidth: CGFloat = 420
        static let sheetRadius: CGFloat = 26
        /// The slab's edge and every rule inside it.
        static let rule: CGFloat = 2
        /// How far the slab's lip shows under its face.
        static let slabLip: CGFloat = 6
        /// The lip under a key, and under a round stop.
        static let keyLip: CGFloat = 4
        static let stopLip: CGFloat = 8
        static let keyRadius: CGFloat = 13
        /// The tab bar at the foot of the slab, and one tab inside it.
        static let tabBarHeight: CGFloat = 60
        static let tab: CGFloat = 42
        /// A day's stop on the Journey path: the face, on `pathLip`.
        static let pathStop = CGSize(width: 52, height: 42)
        static let pathLip: CGFloat = 7
        /// The slab's soft shadow (blur and downward offset), drawn under its lip.
        static let sheetShadowBlur: CGFloat = 34
        static let sheetShadowY: CGFloat = 18
        /// Transparent room around the slab in the popup window for that shadow.
        static let shadowMargin: CGFloat = 60
        /// The slab's top edge under the menu bar.
        static let menuBarGap: CGFloat = 8
        static let headerHeight: CGFloat = 64
        static let sectionHorizontal: CGFloat = 20
        static let sectionVertical: CGFloat = 16
        /// A key's whole height, lip included.
        static let pill: CGFloat = 44
        static let largePill: CGFloat = 50
        static let field: CGFloat = 46
        static let segmentTrack: CGFloat = 36
        static let segmentCell = CGSize(width: 44, height: 30)
        static let appearanceTrack: CGFloat = 34
        static let appearanceCell = CGSize(width: 40, height: 28)
        static let toggle = CGSize(width: 48, height: 28)
        static let toggleKnob: CGFloat = 20
        static let badge: CGFloat = 24
        static let iconChip: CGFloat = 32
        /// A goal's stop on Today: the face, on `stopLip`.
        static let stop = CGSize(width: 58, height: 47)
        static let ring: CGFloat = 64
        static let ringStroke: CGFloat = 6
        static let jug = CGSize(width: 88, height: 112)
        static let calendarDay: CGFloat = 26
        /// Journey and Me share one content height, so switching between them never
        /// resizes; Today sizes to its content.
        static let wideSectionHeight: CGFloat = 596
    }

    /// Timings measured from the direction's reference (the ios-design-direction skill).
    enum Motion {
        /// An object flying to a new home: straight line, half way in about 55 ms, no overshoot.
        static let fly = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.25)
        /// The three beats of a scene change: swell, tuck away, wipe.
        static let swell = Animation.easeOut(duration: 0.4)
        static let tuck = Animation.easeIn(duration: 0.2)
        static let wipe = Animation.linear(duration: 0.12)
        /// The slab's height following its content.
        static let sectionResize = Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.25)
        static let reducedResize = Animation.linear(duration: 0.12)
        static let crossFade = Animation.easeInOut(duration: 0.12)
        static let ring = Animation.easeInOut(duration: 0.35)
        /// How long a shrinking window keeps its old height so the slab can animate.
        static let resizeHold: Duration = .milliseconds(300)
    }

    // MARK: Helpers

    static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
            .map { $0 == .darkAqua || $0 == .accessibilityHighContrastDarkAqua } ?? false
    }

    static func color(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { isDark($0) ? dark : light })
    }

    static func rgba(_ red: Int, _ green: Int, _ blue: Int, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: alpha)
    }

    static func hex(_ value: Int) -> NSColor {
        rgba((value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF)
    }
}
