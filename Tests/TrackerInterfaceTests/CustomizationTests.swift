import AppKit
import ChallengeCore
import ChallengeSyncKit
import MacWidgetData
import SwiftUI
import Testing
@testable import DailyChallengeProof

@Suite(.serialized) @MainActor
struct CustomizationTests {
    private let now = ISO8601DateFormatter().date(from: "2026-10-24T12:00:00Z")!

    @Test func colorPersistsResetsAndKeepsExtremeSurfacesReadable() throws {
        let suite = "custom-color-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let previous = NSApplication.shared.appearance
        defer { defaults.removePersistentDomain(forName: suite); NSApplication.shared.appearance = previous }
        let appearance = AppAppearance(defaults: defaults)
        #expect(appearance.customColor == nil)
        appearance.customColor = AppColor(hex: 0xE83096)
        #expect(AppAppearance(defaults: defaults).customColor?.hex == 0xE83096)
        appearance.customColor = nil
        #expect(AppAppearance(defaults: defaults).customColor == nil)
        defaults.set(-1, forKey: AppAppearance.colorKey)
        #expect(AppAppearance(defaults: defaults).customColor == nil)
        for hex in [0xFFFFFF, 0, 0xFF0000, 0x00FF00, 0x0000FF, 0xFFFF00] {
            let color = try #require(AppColor(hex: hex))
            let light = try #require(NSColor(color.surface(dark: false)).usingColorSpace(.sRGB))
            let dark = try #require(NSColor(color.surface(dark: true)).usingColorSpace(.sRGB))
            #expect(min(light.redComponent, light.greenComponent, light.blueComponent) > 0.8)
            #expect(max(dark.redComponent, dark.greenComponent, dark.blueComponent) < 0.25)
        }
    }

    /// This exercises the button's presenter, including native visibility and routing.
    /// The actual click in PopupPanel is also checked using Computer on the installed app.
    @Test func explicitColourPanelOpensAbovePopupAndSavesChanges() throws {
        let suite = "colour-panel-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let app = NSApplication.shared
        let previous = app.appearance
        let panel = NSColorPanel()
        let presenter = AppColorPanel(panel: panel)
        defer {
            panel.orderOut(nil)
            defaults.removePersistentDomain(forName: suite)
            app.appearance = previous
        }
        let appearance = AppAppearance(defaults: defaults)
        presenter.show(for: appearance)
        #expect(panel.isVisible)
        #expect(panel.level.rawValue > NSWindow.Level.popUpMenu.rawValue)
        #expect(!panel.showsAlpha && panel.isContinuous)
        // Merely opening the chooser must not opt into a custom colour.
        #expect(appearance.customColor == nil)
        panel.color = Theme.hex(0xE83096)
        presenter.colorChanged(panel)
        #expect(appearance.customColor?.hex == 0xE83096)
        #expect(AppAppearance(defaults: defaults).customColor?.hex == 0xE83096)
        appearance.customColor = nil
        presenter.synchronize(nil)
        #expect(AppColor(color: Color(nsColor: panel.color))?.hex == 0x3B72FF)
        #expect(appearance.customColor == nil)
        panel.orderOut(nil)
        presenter.show(for: appearance)
        #expect(panel.isVisible)
        #expect(appearance.customColor == nil)
    }

    @Test func repeatCreationIsAtomicAndSurvivesRelaunch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let owner = UUID(), date = now
        let model = TrackerModel(directory: directory, clock: { date })
        model.activate(ownerID: owner)
        model.startChallenge(on: date)
        #expect(model.addExtra("  Stretch  ", schedule: .every(1)) == nil)
        let extra = try #require(model.activeExtras.first)
        #expect(extra.title == "Stretch")
        #expect(extra.schedule == .every(1))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let before = try encoder.encode(model.challenge)
        #expect(model.addExtra("Must not remain", schedule: .every(0)) != nil)
        #expect(try encoder.encode(model.challenge) == before)
        let reopened = TrackerModel(directory: directory, clock: { date })
        reopened.activate(ownerID: owner)
        #expect(reopened.activeExtras.first?.schedule == .every(1))
        #expect(reopened.activeExtras.count == 1)
        #expect(reopened.summary?.isComplete == false)
    }

    @Test func widgetUsesTodayNotHistoryAndExpiresAcrossDST() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let owner = UUID(), date = now
        let model = TrackerModel(directory: directory, clock: { date })
        model.activate(ownerID: owner)
        let yesterday = date.addingTimeInterval(-86400)
        model.startChallenge(on: yesterday, timeZone: TimeZone(identifier: "Europe/London")!)
        model.addWater()
        #expect(model.addExtra("Daily stretch", schedule: .every(1)) == nil)
        model.toggleExtra(try #require(model.activeExtras.first?.id))
        model.selectHistoryDay(yesterday)
        let snapshot = MacWidgetPublisher.snapshot(challenge: model.challenge, now: date,
                                                  color: AppColor(hex: 0xFF6600), appearance: .dark)
        let today = try #require(snapshot.day(at: date))
        #expect(today.water == 450 && today.number == 2)
        #expect(today.extras.first?.done == true)
        let tomorrow = try #require(snapshot.day(at: today.end))
        #expect(tomorrow.water == 0)
        #expect(tomorrow.extras.first?.done == false)
        #expect(tomorrow.end.timeIntervalSince(tomorrow.start) == 25 * 3600)
        #expect(snapshot.day(at: try #require(snapshot.days.last).end) == nil)
        try snapshot.write(to: directory)
        #expect(MacWidgetSnapshot.read(from: directory) == snapshot)
        let empty = MacWidgetPublisher.snapshot(challenge: nil, now: date, color: nil, appearance: .system)
        try empty.write(to: directory)
        #expect(MacWidgetSnapshot.read(from: directory)?.days.isEmpty == true)
        try Data("broken".utf8).write(to: directory.appendingPathComponent(MacWidgetSnapshot.filename))
        #expect(MacWidgetSnapshot.read(from: directory) == nil)
    }

    @Test func widgetPublisherClearsOnAccountMismatch() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "widget-publisher-\(UUID())", owner = UUID(), date = now
        let defaults = UserDefaults(suiteName: suite)!
        let oldAppearance = NSApplication.shared.appearance
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
            NSApplication.shared.appearance = oldAppearance
        }
        let tracker = TrackerModel(directory: directory, clock: { date })
        tracker.activate(ownerID: owner); tracker.startChallenge(on: date); tracker.addWater()
        let auth = ProofModel(fixtureOwnerID: owner, directory: directory)
        let publisher = MacWidgetPublisher(directory: directory, tracker: tracker, auth: auth,
                                           appearance: AppAppearance(defaults: defaults), reload: {})
        #expect(MacWidgetSnapshot.read(from: directory)?.day(at: date)?.water == 450)
        tracker.activate(ownerID: UUID())
        // Observation schedules on the main actor, as in production.
        for _ in 0..<10 { await Task.yield() }
        #expect(MacWidgetSnapshot.read(from: directory)?.days.isEmpty == true)
        withExtendedLifetime(publisher) {}
    }

    @Test func customColourProductionRootsRenderWithoutChangingRecords() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "custom-render-\(UUID())", owner = UUID(), date = now
        let defaults = UserDefaults(suiteName: suite)!
        let previous = NSApplication.shared.appearance
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
            NSApplication.shared.appearance = previous
        }
        let model = TrackerModel(directory: directory, clock: { date })
        model.activate(ownerID: owner); model.startChallenge(on: date); model.addWater()
        for i in 1...10 { #expect(model.addExtra("Task \(i)") == nil) }
        let auth = ProofModel(fixtureOwnerID: owner, directory: directory)
        let appearance = AppAppearance(defaults: defaults)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let before = try encoder.encode(model.challenge)
        for hex in [0xC92B88, 0x00B88A] {
            appearance.customColor = AppColor(hex: hex)
            try DailyGoalsTests.render(TrackerPopup(model: model, auth: auth, appearance: appearance),
                                       name: "custom-today-\(hex)")
        }
        try DailyGoalsTests.render(TrackerPopup(model: model, auth: auth, appearance: appearance, section: .account),
                                   name: "custom-account")
        try DailyGoalsTests.render(ManageExtrasView(model: model), name: "extras-full", width: nil)
        #expect(try encoder.encode(model.challenge) == before)
    }
}
