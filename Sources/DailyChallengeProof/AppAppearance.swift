import AppKit
import ChallengeSyncKit
import Combine
import Observation
import SwiftUI

/// Device-local presentation only; never stored in a challenge or auth record.
enum AppearancePreference: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    func appearanceName(increasedContrast: Bool = false) -> NSAppearance.Name? {
        switch self {
        case .system: nil
        case .light: increasedContrast ? .accessibilityHighContrastAqua : .aqua
        case .dark: increasedContrast ? .accessibilityHighContrastDarkAqua : .darkAqua
        }
    }

    func appearance(increasedContrast: Bool = false) -> NSAppearance? {
        appearanceName(increasedContrast: increasedContrast).flatMap { NSAppearance(named: $0) }
    }
}

@MainActor @Observable
final class AppAppearance {
    static let storageKey = "appearancePreference"
    static let colorKey = "customAppColor"
    var customColor: AppColor? {
        didSet {
            if let customColor { defaults.set(customColor.hex, forKey: Self.colorKey) }
            else { defaults.removeObject(forKey: Self.colorKey) }
            colorPanel?.synchronize(customColor)
        }
    }
    @ObservationIgnored private var colorPanel: AppColorPanel?

    func chooseColor() {
        if colorPanel == nil { colorPanel = AppColorPanel() }
        colorPanel?.show(for: self)
    }

    private let defaults: UserDefaults
    private var accessibilityChanges: AnyCancellable?
    var preference: AppearancePreference {
        didSet {
            defaults.set(preference.rawValue, forKey: Self.storageKey)
            apply()
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        customColor = (defaults.object(forKey: Self.colorKey) as? NSNumber).flatMap { AppColor(hex: $0.intValue) }
        preference = AppearancePreference(rawValue: defaults.string(forKey: Self.storageKey) ?? "") ?? .system
        apply()
        accessibilityChanges = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .sink { [weak self] _ in
                Task { @MainActor in self?.apply() }
            }
    }

    private func apply() {
        // AppKit owns native controls, menu-bar windows and popovers. A nil
        // override restores live macOS inheritance, rather than sampling it once.
        NSApplication.shared.appearance = preference.appearance(
            increasedContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        )
    }
}

/// The production popup root. The slab is drawn by TrackerView; the popup panel around it
/// stays transparent (PopupPanel), so a window still resizing around the animated slab
/// never shows an unfilled band.
struct TrackerPopup: View {
    let model: TrackerModel
    let auth: ProofModel
    let appearance: AppAppearance
    var section: TrackerSection = .today
    var journey: JourneyMode = .path

    var body: some View {
        TrackerView(model: model, auth: auth, section: section, journey: journey)
            .environment(appearance)
            .environment(\.appColor, appearance.customColor)
            // minHeight 0: a window not yet grown to the content still shows it from the top.
            // The width keeps the sheet's 420 pt minimum, so no host can squeeze or clip it.
            .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
    }
}

extension View {
    /// The ground's colour behind popovers and standalone renders, where no slab exists.
    func trackerSurface() -> some View {
        background(AppSurface())
    }
}

/// The app-colour key: its face is the chosen colour (the accent while none is chosen) on a lip
/// of the same hue at 80% brightness, and its glyph is whichever of ink and white reads on it.
private struct SwatchKeyStyle: ButtonStyle {
    let color: AppColor?
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        let lip: CGFloat = 3
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let rgb = color.map { Theme.hex($0.hex) }.map { [Double($0.redComponent), Double($0.greenComponent), Double($0.blueComponent)] }
        let under = rgb.map { Color(.sRGB, red: $0[0] * 0.8, green: $0[1] * 0.8, blue: $0[2] * 0.8) } ?? Theme.accentLip
        configuration.label
            .foregroundStyle(rgb.map { Self.luminance($0) > 0.3 ? Color(nsColor: Theme.Palette.ink) : .white } ?? Theme.onAccent)
            .frame(width: 46, height: 27)
            .background(shape.fill(color?.color ?? Theme.accent))
            .focusHalo(isFocused, shape: shape)
            .offset(y: configuration.isPressed ? lip : 0)
            .padding(.bottom, lip)
            .background(alignment: .bottom) { shape.fill(configuration.isPressed ? .clear : under).padding(.top, lip) }
            .contentShape(Rectangle())
            .transaction(value: configuration.isPressed) { $0.animation = nil }
            .pressFeedback(configuration.isPressed)
    }

    /// Relative luminance (WCAG): ink reads on a face above about 0.3, white below it.
    static func luminance(_ rgb: [Double]) -> Double {
        let linear = rgb.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }
}

/// Appearance row: A (System) / sun (Light) / moon (Dark), icon-only with tooltips.
struct AppearanceSettings: View {
    @Environment(AppAppearance.self) private var appearance

    var body: some View {
        @Bindable var appearance = appearance
        VStack(spacing: 8) {
            SettingRow(symbol: "circle.lefthalf.filled", title: "Appearance") {
                IconSegmented(selection: $appearance.preference, options: [
                    .init(value: .system, text: "A", label: "System: follows macOS"),
                    .init(value: .light, symbol: "sun.max", label: "Light"),
                    .init(value: .dark, symbol: "moon", label: "Dark")
                ], cell: Theme.Size.appearanceCell)
            }
            .help("System follows macOS. This choice is saved only on this Mac.")
            SettingRow(symbol: "paintpalette", title: "App colour") {
                Button { appearance.chooseColor() } label: {
                    Image(systemName: "paintpalette.fill").font(.system(size: 13, weight: .bold))
                }
                .buttonStyle(SwatchKeyStyle(color: appearance.customColor))
                .accessibilityLabel("Choose app colour")
                .help("Open the colour picker. Saved on this Mac.")
                Button("Reset") { appearance.customColor = nil }
                    .buttonStyle(KeyStyle.plain(height: 30))
                    .disabled(appearance.customColor == nil)
                    .help("Restore the original app colours")
            }
        }
    }
}
