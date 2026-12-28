import SwiftUI
import WidgetKit

@main
struct ChallengeWidgets: WidgetBundle {
    var body: some Widget {
        WaterWidget()
        RequirementsWidget()
        ExtrasWidget()
    }
}

struct WaterWidget: Widget {
    static let kind = WidgetKinds.water
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: ChallengeWidgetProvider()) { entry in
            WidgetSurface(entry: entry, destination: "today") { WaterWidgetView(entry: entry) }
        }
        .configurationDisplayName("Water")
        .description("Log a glass toward your daily water goal, or undo today's latest pour. On the Lock Screen, today's total only.")
        // D-W2: the Lock Screen gets the read-only water total only, hidden while locked.
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}
struct RequirementsWidget: Widget {
    static let kind = WidgetKinds.requirements
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: ChallengeWidgetProvider()) { entry in
            WidgetSurface(entry: entry, destination: "today") { RequirementsWidgetView(entry: entry) }
        }
        .configurationDisplayName("Daily requirements")
        .description("See your water progress and tick off your two activities, diet and reading.")
        .supportedFamilies([.systemMedium])
    }
}
struct ExtrasWidget: Widget {
    static let kind = WidgetKinds.extras
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: ChallengeWidgetProvider()) { entry in
            WidgetSurface(entry: entry, destination: "extras") { ExtrasWidgetView(entry: entry) }
        }
        .configurationDisplayName("Extras")
        .description("Tick your optional daily to-dos. Open the app to manage them.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}
