import AppKit
import SwiftUI

/// Own the presentation instead of relying on SwiftUI ColorPicker's implicit colour
/// well activation inside our nonactivating, pop-up-menu-level panel.
@MainActor
final class AppColorPanel: NSObject {
    private let panel: NSColorPanel
    private weak var appearance: AppAppearance?
    private var synchronizing = false

    init(panel: NSColorPanel = .shared) {
        self.panel = panel
        super.init()
    }

    func show(for appearance: AppAppearance) {
        self.appearance = appearance
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.color = NSColor(appearance.customColor?.color ?? Color(nsColor: Theme.Palette.cobalt))
        panel.showsAlpha = false
        panel.isContinuous = true
        panel.title = "App colour"
        // NSColorPanel normally floats at level 3; our popup is level 101.
        // Keep the chooser above the popup, including when the app wasn't active.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        if !panel.isVisible { panel.center() }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    func synchronize(_ color: AppColor?) {
        guard panel.isVisible else { return }
        let selected = NSColor(color?.color ?? Color(nsColor: Theme.Palette.cobalt))
        guard panel.color != selected else { return }
        // NSColorPanel sends its action even for programmatic assignments. A Reset
        // must stay nil rather than turning the default swatch into a custom colour.
        synchronizing = true
        defer { synchronizing = false }
        panel.color = selected
    }

    @objc func colorChanged(_ sender: NSColorPanel) {
        guard !synchronizing else { return }
        appearance?.customColor = AppColor(color: Color(nsColor: sender.color))
    }
}
