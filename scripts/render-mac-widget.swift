// Compile with -D WIDGET_RENDER and the two widget source files; fixture only.
import AppKit
import SwiftUI
import WidgetKit

@main @MainActor
struct RenderWidgets {
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath: CommandLine.arguments[1])
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for (family, size, name) in [
            (WidgetFamily.systemSmall, CGSize(width: 170, height: 170), "small"),
            (.systemMedium, CGSize(width: 360, height: 170), "medium"),
            (.systemLarge, CGSize(width: 360, height: 380), "large")
        ] {
            for dark in [false, true] {
                let view = TodayWidgetView(entry: TodayProvider.preview, previewFamily: family)
                    .environment(\.colorScheme, dark ? .dark : .light)
                    .padding(16)
                    .frame(width: size.width, height: size.height)
                    .background(dark ? Color(red: 0.10, green: 0.12, blue: 0.22) : Color(red: 0.94, green: 0.96, blue: 1))
                let host = NSHostingView(rootView: view)
                let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = host
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { fatalError("No bitmap") }
                host.cacheDisplay(in: host.bounds, to: bitmap)
                try bitmap.representation(using: .png, properties: [:])!.write(
                    to: output.appendingPathComponent("widget-\(name)-\(dark ? "dark" : "light").png"))
                window.close()
            }
        }
    }
}
