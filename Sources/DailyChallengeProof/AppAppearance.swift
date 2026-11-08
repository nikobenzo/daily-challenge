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

/// The production popup root. The glass sheet and the detached footer are drawn by
/// TrackerView; the popup panel around them stays transparent (PopupPanel), so a window
/// still resizing around the animated glass never shows an unfilled band.
struct TrackerPopup: View {
    let model: TrackerModel
    let auth: ProofModel
    let appearance: AppAppearance
    var section: TrackerSection = .today

    var body: some View {
        TrackerView(model: model, auth: auth, section: section)
            .environment(appearance)
            .environment(\.appColor, appearance.customColor)
            // minHeight 0: a window not yet grown to the content still shows it from the top.
            // The width keeps the sheet's 420 pt minimum, so no host can squeeze or clip it.
            .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
    }
}

extension View {
    /// An opaque themed surface for popovers and standalone renders, where no glass sheet exists.
    func trackerSurface() -> some View {
        background(AppSurface())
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
                ], cell: Theme.Size.appearanceCell, track: Theme.Size.appearanceTrack)
            }
            .help("System follows macOS. This choice is saved only on this Mac.")
            SettingRow(symbol: "paintpalette", title: "App colour") {
                Button { appearance.chooseColor() } label: {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(appearance.customColor?.color ?? Color(nsColor: Theme.hex(0x3B72FF)))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.textSecondary, lineWidth: 1))
                        .overlay {
                            Image(systemName: "paintpalette.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(4)
                                .background(Circle().fill(.black.opacity(0.55)))
                        }
                        .frame(width: 46, height: 30)
                        .contentShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Choose app colour")
                .help("Open the colour picker. Saved on this Mac.")
                Button("Reset") { appearance.customColor = nil }
                    .buttonStyle(.plain)
                    .font(Theme.Fonts.caption)
                    .disabled(appearance.customColor == nil)
                    .help("Restore the original app colours")
            }
        }
    }
}
