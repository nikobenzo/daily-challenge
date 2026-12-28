import SwiftUI
import Testing
import UIKit
@testable import Daily_Challenge

// The brand layer's promises that a picture does not prove: contrast, the smallest text size,
// that every pictogram can be drawn, and that the shared artwork is in the app.

private func hex(_ color: Color, _ style: UIUserInterfaceStyle) -> Int {
    var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
    UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        .getRed(&red, green: &green, blue: &blue, alpha: &alpha)
    return Int((red * 255).rounded()) << 16 | Int((green * 255).rounded()) << 8 | Int((blue * 255).rounded())
}

@Test func thePaletteIsTheSixBrandColours() {
    #expect(hex(Brand.Palette.ink, .light) == 0x101B34)
    #expect(hex(Brand.Palette.cobalt, .light) == 0x123CF0)
    #expect(hex(Brand.Palette.glacier, .light) == 0xAACDFF)
    #expect(hex(Brand.Palette.mist, .light) == 0xE8EDF5)
    #expect(hex(Brand.Palette.vermilion, .light) == 0xED3827)
    #expect(hex(Brand.Palette.pearl, .light) == 0xF8F9FC)
    // A palette colour is the same in both appearances; a role is not.
    #expect(hex(Brand.Palette.ink, .dark) == 0x101B34)
}

@Test func rolesResolveToTheirToneInEachAppearance() {
    let roles: [(Color, Brand.Tone.Pair)] = [
        (Brand.ground, Brand.Tone.ground), (Brand.surface, Brand.Tone.surface), (Brand.track, Brand.Tone.track),
        (Brand.separator, Brand.Tone.separator), (Brand.inactive, Brand.Tone.inactive), (Brand.text, Brand.Tone.text),
        (Brand.textSecondary, Brand.Tone.textSecondary), (Brand.outline, Brand.Tone.outline),
        (Brand.accent, Brand.Tone.accent), (Brand.onAccent, Brand.Tone.onAccent),
        (Brand.accentSoft, Brand.Tone.accentSoft), (Brand.onAccentSoft, Brand.Tone.onAccentSoft),
        (Brand.detail, Brand.Tone.detail), (Brand.danger, Brand.Tone.danger),
    ]
    for (role, tone) in roles {
        #expect(hex(role, .light) == tone.light)
        #expect(hex(role, .dark) == tone.dark)
    }
    // The ground is Pearl in Light and Ink in Dark; the accent is Cobalt, then Glacier.
    #expect(Brand.Tone.ground == (0xF8F9FC, 0x101B34))
    #expect(Brand.Tone.accent == (0x123CF0, 0xAACDFF))
}

@Test func textMeetsContrastAAInLightAndDark() {
    #expect(abs(Brand.contrast(0x000000, 0xFFFFFF) - 21) < 0.01)
    for pair in Brand.textPairs {
        #expect(Brand.contrast(pair.text.light, pair.fill.light) >= 4.5, "\(pair.name), Light")
        #expect(Brand.contrast(pair.text.dark, pair.fill.dark) >= 4.5, "\(pair.name), Dark")
    }
    for pair in Brand.glyphPairs {
        #expect(Brand.contrast(pair.glyph.light, pair.fill.light) >= 3, "\(pair.name), Light")
        #expect(Brand.contrast(pair.glyph.dark, pair.fill.dark) >= 3, "\(pair.name), Dark")
    }
    // Why red text is `danger`, not the Vermilion detail: Vermilion does not reach 4.5:1.
    #expect(Brand.contrast(Brand.Tone.detail.light, Brand.Tone.ground.light) < 4.5)
}

@Test func noTextStyleIsSmallerThanFifteenPoints() {
    for style in Brand.TextStyle.allCases { #expect(style.size >= 15, "\(style)") }
    // The display sizes are heavy and tight.
    for style in [Brand.TextStyle.hero, .number, .display] {
        #expect(style.weight == .heavy)
        #expect(style.tracking < 0)
    }
}

@Test @MainActor func everyPictogramCanBeDrawnAndNoneIsTheAppleLogo() {
    for pictogram in GoalPictogram.allCases {
        if let name = pictogram.systemName {
            #expect(UIImage(systemName: name) != nil, "\(pictogram) → \(name)")
            #expect(!name.contains("apple.logo") && !name.contains("applelogo"), "\(pictogram)")
        } else {
            // Drawn in code: the kettlebell and the apple (the fruit).
            #expect(pictogram == .kettlebell || pictogram == .apple)
        }
    }
    let box = CGRect(x: 0, y: 0, width: 24, height: 24)
    for path in [KettlebellShape().path(in: box), AppleShape().path(in: box), WindingPathShape().path(in: box)] {
        #expect(!path.isEmpty)
        #expect(box.insetBy(dx: -0.5, dy: -0.5).contains(path.boundingRect))
    }
    // The five goals: drop, kettlebell, running shoe, apple, open book.
    #expect(GoalWords.defaultPictogram(.workout) == .kettlebell)
    #expect(GoalWords.defaultPictogram(.walk) == .shoe)
    #expect(GoalWords.defaultPictogram(.diet) == .apple)
    #expect(GoalWords.defaultPictogram(.bibleReading) == .book)
}

@Test @MainActor func theBrandMarkAndTheAccentColourAreInTheApp() throws {
    let mark = try #require(UIImage(named: "BrandMark"))
    // The cut-out keeps the jug's proportions, and has an alpha channel to sit on any ground.
    #expect(abs(mark.size.width / mark.size.height - BrandMark.aspect) < 0.01)
    #expect(mark.cgImage?.alphaInfo != CGImageAlphaInfo.none)
    let accent = try #require(UIColor(named: "AccentColor"))
    #expect(hex(Color(uiColor: accent), .light) == Brand.Tone.accent.light)
    #expect(hex(Color(uiColor: accent), .dark) == Brand.Tone.accent.dark)
}
