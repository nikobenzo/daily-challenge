import AppKit
import SwiftUI

/// An sRGB colour saved on this Mac only. No alpha: the surface must stay readable.
struct AppColor: Equatable, Sendable {
    let hex: Int
    init?(hex: Int) {
        guard (0...0xFFFFFF).contains(hex) else { return nil }
        self.hex = hex
    }
    init?(color: Color) {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        func byte(_ component: CGFloat) -> Int { Int((min(1, max(0, component)) * 255).rounded()) }
        self.init(hex: (byte(rgb.redComponent) << 16) | (byte(rgb.greenComponent) << 8) | byte(rgb.blueComponent))
    }
    var color: Color { Color(nsColor: Theme.hex(hex)) }
    /// Mix into a neutral base so white/black and saturated choices remain legible.
    func surface(dark: Bool) -> Color { Self.color(mixed(dark: dark)) }

    /// The slab's lip under that surface: the same hue, darker (80% in Light, half in Dark,
    /// as `Theme.slabLip` is to `Theme.ground`).
    func lip(dark: Bool) -> Color {
        let factor = dark ? 0.5 : 0.8
        return Self.color(mixed(dark: dark).map { $0 * factor })
    }

    /// The slab's 2 pt edge and the rules inside it: a step away from the surface, as
    /// `Theme.separator` is from `Theme.ground` (darker in Light, lighter in Dark).
    func edge(dark: Bool) -> Color {
        Self.color(mixed(dark: dark).map { dark ? $0 + (1 - $0) * 0.14 : $0 * 0.88 })
    }

    private func mixed(dark: Bool) -> [Double] {
        let rgb = Theme.hex(hex)
        let base = dark ? 0.045 : 0.97
        let weight = dark ? 0.20 : 0.13
        return [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map { base * (1 - weight) + Double($0) * weight }
    }

    private static func color(_ rgb: [Double]) -> Color {
        Color(.sRGB, red: rgb[0], green: rgb[1], blue: rgb[2])
    }
}

private struct AppColorKey: EnvironmentKey { static let defaultValue: AppColor? = nil }
extension EnvironmentValues {
    var appColor: AppColor? {
        get { self[AppColorKey.self] }
        set { self[AppColorKey.self] = newValue }
    }
}

struct AppSurface: View {
    @Environment(\.appColor) private var color
    @Environment(\.colorScheme) private var scheme
    var body: some View { (color?.surface(dark: scheme == .dark) ?? Theme.ground).ignoresSafeArea() }
}
