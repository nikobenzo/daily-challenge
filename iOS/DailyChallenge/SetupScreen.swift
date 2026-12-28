import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// Shown only after the server confirmed this account has no challenge yet (an existing
/// one is adopted by sync instead). Start date and zone cannot change once started; the
/// daily five start as the standard targets, and any row can be changed here or later in
/// Me › Daily goals. Accepting them is still one tap on Start challenge.
struct SetupScreen: View {
    @Bindable var tracker: TrackerModel
    @State private var startDate = Date()
    /// Defaults to the phone's zone.
    @State private var timeZone = TimeZone.current
    @State private var choosingZone = false
    @State private var targets = Challenge.Targets.standard
    @State private var editing: GoalField?

    var body: some View {
        let dates = ChallengeDates(timeZone: timeZone)
        PhoneScreen {
            PhoneHeader { SyncChip(tracker: tracker) }
            VStack(alignment: .leading, spacing: 8) {
                Text("Your next 75 days").brandText(.display)
                    .foregroundStyle(Brand.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("Every day, midnight to midnight, all five.")
                    .brandText(.body).foregroundStyle(Brand.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(text: "Your daily five")
                    .accessibilityAddTraits(.isHeader)
                GoalRows(targets: targets) { editing = $0 }
                SectionSeparator()
                Text("Change any of these now, or later in Me.")
                    .brandText(.footnote).foregroundStyle(Brand.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
            .id("fixture-setup-goals")
            RowGroup {
                SectionSeparator()
                DatePicker(selection: $startDate, in: ...tracker.now, displayedComponents: .date) {
                    Label("Start", systemImage: "calendar").brandText(.bodyStrong).foregroundStyle(Brand.text)
                }
                .environment(\.timeZone, timeZone)
                .environment(\.calendar, dates.calendar)
                .frame(minHeight: Brand.Metric.row)
                .accessibilityIdentifier("setup-start")
                SectionSeparator()
                Button { choosingZone = true } label: {
                    HStack {
                        Label("Time zone", systemImage: "globe").brandText(.bodyStrong)
                            .foregroundStyle(Brand.text)
                        Spacer()
                        Text(TimeZoneChoices.title(timeZone, at: tracker.now)).brandText(.body)
                            .foregroundStyle(Brand.textSecondary)
                        RowChevron()
                    }
                    .frame(minHeight: Brand.Metric.row)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Time zone")
                .accessibilityValue(TimeZoneChoices.title(timeZone, at: tracker.now))
                .accessibilityHint("The city whose midnight starts each challenge day")
                .accessibilityIdentifier("setup-zone")
                SectionSeparator()
            }
            Button("Start challenge") { tracker.startChallenge(on: startDate, timeZone: timeZone, targets: targets) }
                .buttonStyle(PrimaryPillStyle(size: .large))
                .accessibilityIdentifier("setup-start-challenge")
            ErrorBanner(tracker: tracker)
            Text(rules).brandText(.footnote).foregroundStyle(Brand.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(isPresented: $choosingZone) {
            TimeZoneSheet(selection: $timeZone, now: tracker.now)
        }
        .sheet(item: $editing) { field in
            NavigationStack {
                GoalEditor(field: field, targets: targets, footnote: "Applies from your start date. You can change it later in Me.") {
                    targets = $0
                    return nil
                }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { editing = nil } }.sharedBackgroundVisibility(.hidden) }
            }
            .brandSheet()
        }
        // The start can't be after the tracker's today (a fixture clock can be behind the device's).
        .onAppear { startDate = min(startDate, tracker.now) }
        #if DEBUG
        .onAppear {
            editing = PhoneFixtures.editingGoal
            if PhoneFixtures.showingTimeZones { choosingZone = true }
        }
        #endif
    }

    private var rules: String {
        "Days follow \(timeZone.identifier), midnight to midnight, including daylight saving. "
            + "The start date and time zone can't be changed after you start. "
            + "Your daily goals can change later; earlier days keep the goals they had. "
            + "Closed unfinished days break the streak. Tracking continues beyond 75. "
            + "Use the same account on your Mac: activity saves on this iPhone first, then syncs."
    }
}

/// Searchable by city, region or zone name, grouped by region, with this iPhone's zone first.
struct TimeZoneSheet: View {
    @Binding var selection: TimeZone
    let now: Date
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let groups = TimeZoneChoices.groups(matching: query)
        NavigationStack {
            List {
                if query.isEmpty {
                    Section { row(.current) } header: { SectionLabel(text: "This iPhone") }
                }
                ForEach(groups, id: \.region) { group in
                    Section {
                        ForEach(group.zones, id: \.identifier) { row($0) }
                    } header: {
                        SectionLabel(text: group.region)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Brand.ground.ignoresSafeArea())
            .overlay {
                if groups.isEmpty {
                    ContentUnavailableView("No matching city", systemImage: "globe",
                                           description: Text("Try a nearby larger city in the same time zone."))
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search for your city")
            .navigationTitle("Time zone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }.sharedBackgroundVisibility(.hidden)
            }
        }
        .brandSheet()
    }

    private func row(_ zone: TimeZone) -> some View {
        let selected = zone.identifier == selection.identifier
        return Button {
            selection = zone
            dismiss()
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ChallengeDates.city(zone)).brandText(.bodyStrong).foregroundStyle(Brand.text)
                    Text(zone.identifier).brandText(.footnote).foregroundStyle(Brand.textSecondary)
                }
                Spacer()
                Text(ChallengeDates.offset(zone, at: now)).brandText(.footnote).monospacedDigit()
                    .foregroundStyle(Brand.textSecondary)
                Image(systemName: "checkmark").font(.system(size: 15, weight: .heavy)).foregroundStyle(Brand.accent)
                    .opacity(selected ? 1 : 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Brand.ground)
        .listRowSeparatorTint(Brand.separator)
        .accessibilityLabel("\(ChallengeDates.city(zone)), \(zone.identifier), \(ChallengeDates.offset(zone, at: now))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
