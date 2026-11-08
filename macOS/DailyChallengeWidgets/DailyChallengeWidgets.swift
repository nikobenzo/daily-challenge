import SwiftUI
import WidgetKit

struct TodayEntry: TimelineEntry {
    let date: Date
    let snapshot: MacWidgetSnapshot
    var day: MacWidgetSnapshot.Day? { snapshot.day(at: date) }
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { Self.preview }
    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(context.isPreview ? Self.preview : TodayEntry(date: Date(), snapshot: read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let now = Date()
        let snapshot = read()
        var entries = [TodayEntry(date: now, snapshot: snapshot)]
        entries += snapshot.days.filter { $0.start > now }.map { TodayEntry(date: $0.start, snapshot: snapshot) }
        if let end = snapshot.days.last?.end, end > now {
            entries.append(TodayEntry(date: end, snapshot: snapshot))
        }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(3600))))
    }
    private func read() -> MacWidgetSnapshot {
        guard let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: MacWidgetSnapshot.group),
              let snapshot = MacWidgetSnapshot.read(from: directory) else {
            return .init(colorHex: nil, appearance: "system", days: [])
        }
        return snapshot
    }
    static var preview: TodayEntry {
        let now = Date()
        return .init(date: now, snapshot: .init(colorHex: nil, appearance: "system", days: [
            .init(start: now.addingTimeInterval(-3600), end: now.addingTimeInterval(3600), number: 12,
                  water: 1800, goal: 4000,
                  requirements: [.init(id: "water", title: "Water", done: false),
                                 .init(id: "workout", title: "Workout", done: true),
                                 .init(id: "walk", title: "Walk", done: false),
                                 .init(id: "diet", title: "Clean diet", done: true),
                                 .init(id: "reading", title: "Reading", done: false)],
                  extras: [.init(id: "1", title: "Plan the week", done: false),
                           .init(id: "2", title: "Call family", done: true)])
        ]))
    }
}

struct TodayWidgetView: View {
    let entry: TodayEntry
    var previewFamily: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var systemFamily
    private var family: WidgetFamily { previewFamily ?? systemFamily }
    @Environment(\.colorScheme) private var scheme
    private var dark: Bool {
        entry.snapshot.appearance == "dark" || (entry.snapshot.appearance != "light" && scheme == .dark)
    }
    private var tint: Color {
        let hex = entry.snapshot.colorHex ?? 0x3B72FF
        return Color(.sRGB, red: Double((hex >> 16) & 255) / 255,
                     green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    var body: some View {
        content
            .foregroundStyle(dark ? Color.white : Color(red: 0.06, green: 0.09, blue: 0.16))
            .containerBackground(for: .widget) {
                ZStack {
                    dark ? Color(red: 0.06, green: 0.07, blue: 0.12) : Color(red: 0.97, green: 0.98, blue: 1)
                    tint.opacity(dark ? 0.15 : 0.10)
                }
            }
            .widgetURL(URL(string: "dailychallenge://today"))
            .privacySensitive()
    }
    @ViewBuilder private var content: some View {
        if let day = entry.day {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Daily Challenge", systemImage: "drop.circle.fill").font(.caption.bold())
                    Spacer(minLength: 0)
                    if family != .systemSmall { Text("Day \(day.number)").font(.caption.bold()) }
                }
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(day.water) ml").font(.system(.title2, design: .rounded).bold()).minimumScaleFactor(0.7)
                        Text("of \(day.goal) ml").font(.caption)
                        ProgressView(value: min(Double(day.water) / Double(max(day.goal, 1)), 1))
                            .tint(dark ? .cyan : .blue)
                            .accessibilityLabel("Water").accessibilityValue("\(day.water) of \(day.goal) millilitres")
                        Text("\(day.requirements.filter(\.done).count) of 5 complete").font(.caption.bold())
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if family != .systemSmall {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(day.requirements) { item in row(item) }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if family == .systemLarge {
                    Divider()
                    Text("EXTRAS · \(day.extras.filter(\.done).count)/\(day.extras.count)").font(.caption.bold())
                    if day.extras.isEmpty { Text("Add your own to-dos in the app.").font(.caption) }
                    ForEach(Array(day.extras.prefix(4))) { item in row(item) }
                    if day.extras.count > 4 { Text("+\(day.extras.count - 4) more in the app").font(.caption) }
                }
                Spacer(minLength: 0)
                Text("Open to log progress").font(.caption2).opacity(0.75)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Label("Daily Challenge", systemImage: "drop.circle.fill").font(.headline)
                Text("Open the app to see today's progress.").font(.caption)
            }
        }
    }
    private func row(_ item: MacWidgetSnapshot.Item) -> some View {
        HStack(spacing: 6) {
            Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(item.done ? (dark ? Color.mint : Color(red: 0.08, green: 0.45, blue: 0.23)) : .secondary)
            Text(item.title).lineLimit(1)
            if item.late && !item.done { Text("Late").font(.caption2).bold() }
        }
        .font(.caption)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityValue(item.done ? "Done" : item.late ? "Not done, late" : "Not done")
    }
}

#if !WIDGET_RENDER
@main
#endif
struct DailyChallengeMacWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: MacWidgetSnapshot.kind, provider: TodayProvider()) { TodayWidgetView(entry: $0) }
            .configurationDisplayName("Today · This Mac")
            .description("Your water, daily five and extras from this Mac. Click to open the Mac app.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
