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
    func surface(dark: Bool) -> Color {
        let rgb = Theme.hex(hex)
        let base = dark ? 0.045 : 0.97
        let weight = dark ? 0.20 : 0.13
        return Color(.sRGB, red: base * (1 - weight) + rgb.redComponent * weight,
                     green: base * (1 - weight) + rgb.greenComponent * weight,
                     blue: base * (1 - weight) + rgb.blueComponent * weight)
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
    var body: some View { (color?.surface(dark: scheme == .dark) ?? Theme.solidGlass).ignoresSafeArea() }
}
