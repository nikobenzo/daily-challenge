import SwiftUI

@main
struct DailyChallengeApp: App {
    @State private var app: PhoneApp = {
        #if DEBUG
        PerfProbe.startIfAsked()
        if let fixture = PhoneFixtures.app() {
            PerfProbe.mark("launch.appReady")
            PerfProbe.drive(fixture)
            return fixture
        }
        #endif
        return PhoneApp.production()
    }()
    @Environment(\.scenePhase) private var phase

    @ViewBuilder private var root: some View {
        #if DEBUG
        if PhoneFixtures.showingBrandGallery { BrandGallery().tint(Brand.accent) } else { RootView(app: app) }
        #else
        RootView(app: app)
        #endif
    }

    var body: some Scene {
        WindowGroup {
            root.preferredColorScheme(app.appearance.colorScheme)
        }
        .onChange(of: phase) { _, phase in
            switch phase {
            case .active: app.becameActive()
            case .background: app.enteredBackground()
            default: break
            }
        }
        // Sync and reminder planning while suspended, at times iOS chooses. No other background work.
        .backgroundTask(.appRefresh(PhoneApp.refreshTaskID)) {
            await app.backgroundRefresh()
        }
    }
}
