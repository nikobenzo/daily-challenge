import SwiftUI

struct MacWidgetSettings: View {
    @State private var showing = false
    var body: some View {
        Button { showing = true } label: {
            SettingRow(symbol: "rectangle.3.group", title: "Desktop widget") {
                Image(systemName: "info.circle").foregroundStyle(Theme.textSecondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("How to add Daily Challenge to your desktop")
        .popover(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Today on your desktop").font(Theme.Fonts.appName)
                Text("Right-click your desktop, choose Edit Widgets, then search for Daily Challenge and choose Today · This Mac.")
                Text("Choose small for water, medium for the daily five, or large to include your extras. Entries marked From iPhone open iPhone Mirroring.")
                Text("Click the widget to open Today and log progress. It refreshes from this Mac's saved changes.")
            }
            .font(Theme.Fonts.caption)
            .foregroundStyle(Theme.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(16).frame(width: 300).trackerSurface()
        }
    }
}
