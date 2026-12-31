import SwiftUI

struct MacWidgetSettings: View {
    @Environment(TipDesk.self) private var desk: TipDesk?

    static let tip = Tip(id: "desktop-widget", title: "Today on your desktop", notes: [
        "Right-click your desktop, choose Edit Widgets, then search for Daily Challenge and choose Today · This Mac.",
        "Choose small for water, medium for the daily five, or large to include your extras. Entries marked From iPhone open iPhone Mirroring.",
        "Click the widget to open Today and log progress. It refreshes from this Mac's saved changes.",
    ])

    var body: some View {
        // The whole row is the key; the tip's arrow points at the "i" at its end.
        Button { desk?.toggle(Self.tip) } label: {
            SettingRow(symbol: "rectangle.3.group", title: "Desktop widget") {
                TipMark(tip: Self.tip, symbol: "info.circle")
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("How to add Daily Challenge to your desktop")
        .accessibilityHint(Self.tip.notes.joined(separator: " "))
    }
}
