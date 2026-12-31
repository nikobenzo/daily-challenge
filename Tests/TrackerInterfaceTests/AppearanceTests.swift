import AppKit
import ChallengeCore
import SwiftUI
import Testing
@testable import ChallengeSyncKit
@testable import DailyChallengeProof

@Suite(.serialized) @MainActor
struct AppearanceTests {
    private func withPreferences(_ body: (AppAppearance, UserDefaults) throws -> Void) throws {
        let suite = "appearance-tests-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let previous = NSApplication.shared.appearance
        defer {
            NSApplication.shared.appearance = previous
            defaults.removePersistentDomain(forName: suite)
        }
        try body(AppAppearance(defaults: defaults), defaults)
    }

    @Test func preferencePersistenceAndLiveNativeMapping() throws {
        try withPreferences { model, defaults in
            #expect(model.preference == .system)
            #expect(NSApplication.shared.appearance == nil)
            for preference in AppearancePreference.allCases {
                model.preference = preference
                #expect(defaults.string(forKey: AppAppearance.storageKey) == preference.rawValue)
                #expect(NSApplication.shared.appearance?.name == preference.appearance(increasedContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)?.name)
                #expect(AppAppearance(defaults: defaults).preference == preference)
            }
            #expect(AppearancePreference.light.appearanceName(increasedContrast: true) == .accessibilityHighContrastAqua)
            #expect(AppearancePreference.dark.appearanceName(increasedContrast: true) == .accessibilityHighContrastDarkAqua)
            #expect(AppearancePreference.system.appearance(increasedContrast: true) == nil)
            defaults.set("invalid", forKey: AppAppearance.storageKey)
            #expect(AppAppearance(defaults: defaults).preference == .system)
            #expect(NSApplication.shared.appearance == nil)
        }
    }

    /// Uses the production root and native application appearance, NOT a test-added
    /// solid background or a forced SwiftUI colorScheme. No real auth/data access.
    /// The popup is one solid slab in a transparent window, with the tab bar at its foot once
    /// signed in: the slab's face must be the opaque ground of the appearance (Pearl in Light,
    /// Ink in Dark), so no desktop shows through, and everything outside the slab must be
    /// transparent apart from its lip and its soft shadow, never a half-filled band.
    @Test func productionPopupSurfacesStandOnAnOpaqueAdaptiveSlab() throws {
        try withPreferences { appearance, _ in
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let owner = UUID()
            let now = ISO8601DateFormatter().date(from: "2026-10-08T12:00:00Z")!
            let model = TrackerModel(directory: directory, clock: { now })
            model.activate(ownerID: owner)
            let auth = ProofModel(fixtureOwnerID: owner, directory: directory)
            let signedOut = ProofModel(fixtureOwnerID: nil, directory: directory)
            // Setup with an injected zone, so the render does not depend on this Mac's.
            try renderLiveModes(
                TrackerView(model: model, auth: auth, setupTimeZone: TimeZone(identifier: "America/New_York")!)
                    .environment(appearance)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top),
                name: "setup-new-york", appearance: appearance
            )
            let york = TimeZone(identifier: "America/New_York")!
            try renderLiveModes(TimeZoneList(selection: .constant(york), now: now, done: {}),
                                name: "time-zone-list", appearance: appearance, surface: .opaque)
            try renderLiveModes(TimeZoneList(selection: .constant(york), now: now, done: {}, query: "syd"),
                                name: "time-zone-search", appearance: appearance, surface: .opaque)
            for setup in [true, false] {
                if !setup {
                    model.startChallenge(on: now)
                    model.addWater()
                    model.addWater()
                }
                // Setup stands where Today will; Journey is drawn in each of its three views.
                let screens: [(section: TrackerSection, journey: JourneyMode, name: String)] = setup
                    ? [(.today, .path, "setup")]
                    : [(.today, .path, "today"), (.journey, .path, "journey"), (.journey, .calendar, "journey-calendar"),
                       (.journey, .badges, "journey-badges"), (.me, .path, "me")]
                for screen in screens {
                    if screen.section == .journey { model.selectHistoryDay(now) }
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = .sortedKeys
                    let before = try encoder.encode(model.challenge)
                    try renderLiveModes(
                        TrackerPopup(model: model, auth: auth, appearance: appearance, section: screen.section, journey: screen.journey),
                        name: screen.name, appearance: appearance
                    )
                    #expect(try encoder.encode(model.challenge) == before)
                }
            }
            // Enough activity that the Activity list under Journey's calendar scrolls.
            model.showToday()
            for _ in 0..<4 { model.addWater() }
            try renderRetainedWindowTransitions(model: model, auth: auth, appearance: appearance)
            model.enableCorrections()
            try renderLiveModes(TrackerPopup(model: model, auth: auth, appearance: appearance, section: .journey, journey: .calendar),
                                name: "journey-calendar-editing", appearance: appearance)
            model.showToday()
            model.addCustomWater("3600")
            try renderLiveModes(TrackerPopup(model: model, auth: auth, appearance: appearance), name: "today-overflow", appearance: appearance)
            try renderLiveModes(TrackerPopup(model: model, auth: signedOut, appearance: appearance), name: "sign-in", appearance: appearance)
            try renderLiveModes(CustomPourView(amount: .constant(""), cancel: {}, submit: {}), name: "custom-disabled", appearance: appearance, surface: .opaque)
            try renderLiveModes(CustomPourView(amount: .constant("250"), cancel: {}, submit: {}), name: "custom-enabled", appearance: appearance, surface: .opaque)
        }
    }

    /// Today's Extras section on the production root in Light and Dark: with no extras the
    /// slim "Add your own to-dos" row, collapsed and with its add field dropped down; with
    /// them the checklist under the goal stops (collapsible, its add field away until the plus
    /// key asks for it); plus the extras key on the day card of Journey's calendar and the
    /// Manage extras popover, empty, in use and at the cap.
    @Test func extrasSectionStandsOnTheSlabInBothAppearances() throws {
        try withPreferences { appearance, _ in
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let owner = UUID()
            let now = ISO8601DateFormatter().date(from: "2026-10-08T12:00:00Z")!
            let model = TrackerModel(directory: directory, clock: { now })
            model.activate(ownerID: owner)
            model.startChallenge(on: now)
            model.addWater()
            model.addWater()
            let auth = ProofModel(fixtureOwnerID: owner, directory: directory)
            /// The row is toggled exactly as a click does, through the probe notification.
            @MainActor func todayHeight(extrasRowToggled: Bool = false) -> CGFloat {
                let host = NSHostingView(rootView: TodayTrackerView(model: model)
                    .environment(\.trackerReduceMotionOverride, true))
                let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 420, height: 640), styleMask: .borderless, backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = host
                defer { window.close() }
                host.layoutSubtreeIfNeeded()
                if extrasRowToggled { Self.toggleExtrasRow() }
                return host.fittingSize.height
            }
            // Empty state: one slim collapsed row under the goal stops, a button that drops the add field down.
            let without = todayHeight()
            let emptyExpanded = todayHeight(extrasRowToggled: true)
            #expect(emptyExpanded > without + Theme.Size.field, "The add field drops down under the row (\(without), \(emptyExpanded))")
            let rowCollapsed = NSHostingView(rootView: VStack(spacing: 0) { ExtrasSection(model: model) }
                .frame(width: 380)).fittingSize.height
            let rowExpanded = NSHostingView(rootView: VStack(spacing: 0) { ExtrasSection(model: model, expanded: true) }
                .frame(width: 380)).fittingSize.height
            #expect(rowCollapsed < 50 && rowExpanded > rowCollapsed + Theme.Size.field,
                    "The empty row starts collapsed and is slim (\(rowCollapsed), \(rowExpanded))")
            try renderLiveModes(TrackerPopup(model: model, auth: auth, appearance: appearance), name: "today-add-extras",
                                appearance: appearance, prepare: Self.toggleExtrasRow)
            try renderLiveModes(ManageExtrasView(model: model), name: "manage-extras-empty", appearance: appearance, surface: .opaque)
            // Adding the first extra from the dropped-down field turns the row into the checklist.
            do {
                let host = NSHostingView(rootView: TodayTrackerView(model: model)
                    .environment(\.trackerReduceMotionOverride, true))
                host.layoutSubtreeIfNeeded()
                Self.toggleExtrasRow()
                let editor = host.fittingSize.height
                #expect(model.addExtra("Stretch for ten minutes") == nil)
                RunLoop.main.run(until: Date().addingTimeInterval(0.3))
                let list = host.fittingSize.height
                // One row and the field it was typed in, which stays for the next extra.
                #expect(list > without + ExtrasChecklist.rowHeight + Theme.Size.field,
                        "The checklist retains a quick-add field (\(without), \(editor), \(list))")
                #expect(model.archiveExtra(model.activeExtras[0].id) == nil)
                RunLoop.main.run(until: Date().addingTimeInterval(0.3))
                #expect(host.fittingSize.height == without, "Archiving the last extra returns the collapsed row")
            }
            PopupProbe.seedExtras(model)
            #expect(model.summary?.extrasTotal == 3 && model.summary?.extrasDone == 1)
            #expect(model.summary?.isComplete == false)
            let with = todayHeight()
            #expect(with >= without + 3 * ExtrasChecklist.rowHeight, "Three extra rows and the section header appear under the goal stops")
            let collapsed = NSHostingView(rootView: VStack(spacing: 0) { ExtrasSection(model: model, expanded: false) }
                .frame(width: 380)).fittingSize.height
            let expanded = NSHostingView(rootView: VStack(spacing: 0) { ExtrasSection(model: model) }
                .frame(width: 380)).fittingSize.height
            #expect(collapsed < 50 && expanded >= collapsed + 3 * ExtrasChecklist.rowHeight,
                    "Collapsed shows only the header (\(collapsed), \(expanded))")
            #expect(expanded - collapsed < 3 * ExtrasChecklist.rowHeight + Theme.Size.field,
                    "With extras the add field stays away until the plus key asks for it (\(collapsed), \(expanded))")
            try renderLiveModes(TrackerPopup(model: model, auth: auth, appearance: appearance), name: "today-extras", appearance: appearance)
            try renderLiveModes(ManageExtrasView(model: model), name: "manage-extras", appearance: appearance, surface: .opaque)
            model.selectHistoryDay(now)
            try renderLiveModes(TrackerPopup(model: model, auth: auth, appearance: appearance, section: .journey, journey: .calendar),
                                name: "journey-calendar-extras", appearance: appearance)
            model.showToday()
            while model.canAddExtra { #expect(model.addExtra("Extra \(model.activeExtras.count + 1)") == nil) }
            try renderLiveModes(ManageExtrasView(model: model), name: "manage-extras-full", appearance: appearance, surface: .opaque)
            // Archiving every extra brings the slim row back (one ticked today is not open, so
            // it is not in activeExtras, but Today still shows it until midnight).
            for extra in model.summary?.extras ?? [] { #expect(model.archiveExtra(extra.id) == nil) }
            #expect(todayHeight() == without)
        }
    }

    /// Carry-over on the production root in Light and Dark (the probe's `today-carryover`
    /// fixture): Today with two late extras and one done today, the extras key on the day card
    /// of Journey's calendar and its day popover the day after (still late, the one done
    /// earlier gone) and on the first day.
    @Test func carriedOverExtrasShowLateAndCompletedOnesLeaveLaterDays() throws {
        try withPreferences { appearance, _ in
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let owner = UUID()
            let clock = PopupProbe.Clock(ISO8601DateFormatter().date(from: "2026-10-08T12:00:00Z")!)
            let today = clock.now
            let model = TrackerModel(directory: directory, clock: { clock.now })
            model.activate(ownerID: owner)
            model.startChallenge(on: PopupProbe.carryOverStart(today))
            model.addWater()
            model.addWater()
            PopupProbe.seedCarryOver(model, clock: clock)
            let auth = ProofModel(fixtureOwnerID: owner, directory: directory)
            // Whole-point height, so the opaque surface reaches the host's top pixel row.
            @MainActor func dayPopover() -> some View {
                let height = ceil(NSHostingView(rootView: ExtrasDayPopover(model: model)).fittingSize.height)
                return ExtrasDayPopover(model: model).frame(height: height).trackerSurface()
            }
            @MainActor func rows() -> [String] {
                let summary = try! #require(model.summary)
                return summary.extras.map { $0.title + (summary.completedExtras.contains($0.id) ? " ✓" : "") + (summary.isLate($0) ? " late" : "") }
            }
            #expect(rows() == ["Stretch for ten minutes late", "Journal one page late", "No phone after 10 pm ✓"])
            #expect(model.activeExtras.map(\.title) == ["Stretch for ten minutes", "Journal one page"])
            try renderLiveModes(TrackerPopup(model: model, auth: auth, appearance: appearance), name: "today-extras-carryover",
                                appearance: appearance)
            model.selectHistoryDay(today.addingTimeInterval(-86_400))
            #expect(rows() == ["Stretch for ten minutes late", "Journal one page late"])
            try renderLiveModes(TrackerPopup(model: model, auth: auth, appearance: appearance, section: .journey, journey: .calendar),
                                name: "journey-calendar-extras-carryover", appearance: appearance)
            try renderLiveModes(dayPopover(), name: "journey-calendar-extras-day-carryover", appearance: appearance,
                                surface: .opaque)
            model.selectHistoryDay(PopupProbe.carryOverStart(today))
            #expect(rows() == ["Stretch for ten minutes", "Journal one page", "Call the dentist ✓"])
            try renderLiveModes(dayPopover(), name: "journey-calendar-extras-day-first", appearance: appearance,
                                surface: .opaque)
        }
    }

    /// Posts the probe's toggle, as a click on Today's Extras row, and lets the change settle.
    private static func toggleExtrasRow() {
        NotificationCenter.default.post(name: PopupProbe.toggleExtrasRow, object: nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }

    /// Every signed-out auth screen on the production root, Light and Dark. Offline
    /// fixtures only: no SDK client, Keychain, network or real account.
    @Test func signedOutAuthScreensStandOnTheSlab() throws {
        try withPreferences { appearance, _ in
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let now = ISO8601DateFormatter().date(from: "2026-10-08T12:00:00Z")!
            let model = TrackerModel(directory: directory, clock: { now })
            let address = "friend@example.com"
            let screens: [(String, ProofModel)] = [
                ("auth-sign-in", ProofModel(fixtureOwnerID: nil, directory: directory)),
                ("auth-create-account", ProofModel(fixtureOwnerID: nil, directory: directory, authStep: .createAccount)),
                ("auth-forgot-password", ProofModel(fixtureOwnerID: nil, directory: directory, authStep: .forgotPassword)),
                ("auth-confirm-code", ProofModel(
                    fixtureOwnerID: nil, directory: directory, authStep: .confirmSignUp(email: address),
                    notice: "We emailed a code to \(address). Enter it to finish creating your account.",
                    resendAvailableAt: Date().addingTimeInterval(42)
                )),
                ("auth-confirm-expired", ProofModel(
                    fixtureOwnerID: nil, directory: directory, authStep: .confirmSignUp(email: address),
                    errorMessage: "That code is wrong or has expired. Check the latest email, or request a new code."
                )),
                ("auth-reset-password", ProofModel(
                    fixtureOwnerID: nil, directory: directory, authStep: .resetPassword(email: address),
                    notice: "If \(address) has an account, we emailed it a code. Enter it with your new password.",
                    resendAvailableAt: Date().addingTimeInterval(42)
                )),
                ("auth-reset-not-saved", ProofModel(
                    fixtureOwnerID: nil, directory: directory, authStep: .forgotPassword,
                    errorMessage: "The password reset was interrupted and your new password was not saved. Start again to get a new code."
                )),
                ("auth-account-exists", ProofModel(
                    fixtureOwnerID: nil, directory: directory,
                    errorMessage: "An account with this email already exists, try signing in."
                ))
            ]
            for (name, auth) in screens {
                if auth.authStep != .forgotPassword || name == "auth-reset-not-saved" {
                    auth.email = name == "auth-sign-in" ? "" : address
                }
                if name == "auth-create-account" {
                    // Too short and no confirmation yet: the render shows the new-password rule.
                    auth.password = "secret-1"
                }
                if name == "auth-reset-password" { auth.code = "12345678" }
                try renderLiveModes(TrackerPopup(model: model, auth: auth, appearance: appearance), name: name, appearance: appearance)
                #expect(auth.ownerID == nil)
            }
        }
    }

    /// The tab bar marks the selected section, and only it, in Light and Dark: its tab wears
    /// the pale accent inside an accent edge, and the other two show the bare ground.
    /// Production root.
    @Test func tabBarMarksTheSelectedSection() throws {
        try withPreferences { appearance, _ in
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let owner = UUID()
            let now = ISO8601DateFormatter().date(from: "2026-10-08T12:00:00Z")!
            let model = TrackerModel(directory: directory, clock: { now })
            model.activate(ownerID: owner)
            model.startChallenge(on: now)
            let auth = ProofModel(fixtureOwnerID: owner, directory: directory)
            // A tab's glyph and name are centred, so a point near its leading edge shows its
            // fill and the middle of its top edge shows its border.
            let sections = TrackerSection.allCases
            for preference in [AppearancePreference.light, .dark] {
                appearance.preference = preference
                let dark = preference == .dark
                let ground = SlabChecks.resolved(Theme.ground, dark: dark)
                for (selectedIndex, section) in sections.enumerated() {
                    let host = NSHostingView(rootView: TrackerPopup(model: model, auth: auth, appearance: appearance, section: section))
                    host.sizingOptions = [.intrinsicContentSize]
                    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 420, height: 640), styleMask: .borderless, backing: .buffered, defer: false)
                    window.isReleasedWhenClosed = false
                    window.contentView = host
                    defer { window.close() }
                    window.setContentSize(host.fittingSize)
                    host.layoutSubtreeIfNeeded()
                    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                    window.setContentSize(host.fittingSize)
                    host.layoutSubtreeIfNeeded()
                    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    let face = try #require(SlabChecks.face(in: host))
                    let name = "\(section.rawValue)-\(preference.rawValue)"
                    for index in sections.indices {
                        let frame = SlabChecks.tab(index, on: face)
                        let fill = try #require(SlabChecks.pixel(bitmap, at: CGPoint(x: frame.minX + 10, y: frame.midY), in: host))
                        let edge = try #require(SlabChecks.pixel(bitmap, at: CGPoint(x: frame.midX, y: frame.minY + 1), in: host))
                        if index == selectedIndex {
                            #expect(SlabChecks.distance(fill, SlabChecks.resolved(Theme.tint, dark: dark)) < SlabChecks.tolerance,
                                    "\(name): the selected tab wears the pale accent (\(SlabChecks.describe(fill)))")
                            #expect(SlabChecks.distance(edge, SlabChecks.resolved(Theme.accent, dark: dark)) < SlabChecks.tolerance,
                                    "\(name): the selected tab has an accent edge (\(SlabChecks.describe(edge)))")
                            #expect(SlabChecks.distance(fill, ground) > 2 * SlabChecks.tolerance,
                                    "\(name): the selected tab must stand out from the ground")
                        } else {
                            #expect(SlabChecks.distance(fill, ground) < SlabChecks.tolerance,
                                    "\(name): tab \(index) is not selected and shows only the ground (\(SlabChecks.describe(fill)))")
                            #expect(SlabChecks.distance(edge, ground) < SlabChecks.tolerance,
                                    "\(name): tab \(index) is not selected and has no edge (\(SlabChecks.describe(edge)))")
                        }
                    }
                }
            }
        }
    }

    private enum Surface { case slab, opaque }

    /// How far below its face the slab's soft shadow can reach: its blur under the offset it is
    /// drawn at (AnimatedPopupStack). Past that the window holds nothing.
    private static let shadowReach = Theme.Size.sheetShadowBlur + Theme.Size.sheetShadowY + Theme.Size.slabLip

    private func assertFilledEdges(_ bitmap: NSBitmapImageRep, name: String) {
        // Standalone popovers keep an opaque themed surface to every edge.
        for y in [0, 1, bitmap.pixelsHigh - 2, bitmap.pixelsHigh - 1] {
            let filled = (0..<bitmap.pixelsWide).allSatisfy { x in
                (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.99
            }
            #expect(filled, "\(name): unfilled edge at row \(y)")
        }
    }

    /// The slab as a render shows it: its face is the opaque ground of the appearance, its lip
    /// shows under the face, and past its 26 pt corner there is no more than its soft shadow.
    private func assertSlab(_ bitmap: NSBitmapImageRep, host: NSView, name: String, dark: Bool) throws {
        let face = try #require(SlabChecks.face(in: host), "\(name): the production root must draw the slab")
        let ground = try #require(SlabChecks.pixel(bitmap, at: SlabChecks.groundPoint(face), in: host))
        #expect(ground.alphaComponent > 0.99, "\(name): the slab must be opaque, so no desktop shows through")
        #expect(SlabChecks.distance(ground, SlabChecks.resolved(Theme.ground, dark: dark)) < SlabChecks.tolerance,
                "\(name): \(dark ? "Dark" : "Light") ground (\(SlabChecks.describe(ground)))")
        let lip = try #require(SlabChecks.pixel(bitmap, at: CGPoint(x: face.midX, y: face.maxY + Theme.Size.slabLip / 2), in: host))
        #expect(lip.alphaComponent > 0.99, "\(name): the lip under the face is solid")
        #expect(SlabChecks.distance(lip, SlabChecks.resolved(Theme.slabLip, dark: dark)) < SlabChecks.tolerance,
                "\(name): the slab stands on its lip (\(SlabChecks.describe(lip)))")
        // Outside the corner only the slab's soft shadow shows (dark, faint), never the ground
        // or a system material.
        let corner = try #require(SlabChecks.pixel(bitmap, at: CGPoint(x: face.minX, y: face.minY), in: host))
        #expect(corner.alphaComponent < 0.25, "\(name): outside the 26 pt corner is no more than shadow")
        #expect(corner.alphaComponent < 0.01 || corner.redComponent < 0.4, "\(name): outside the 26 pt corner is no ground")
    }

    /// Below the slab a retained or oversized window is invisible, never a band: under the lip
    /// there is no more than the slab's soft shadow, and past the shadow's reach, where the
    /// host is tall enough to show it (`pastShadow`), nothing at all.
    private func assertTransparentBelowSlab(_ bitmap: NSBitmapImageRep, host: NSView, name: String, dark: Bool,
                                            pastShadow: Bool = true) throws {
        let face = try #require(SlabChecks.face(in: host), "\(name): the production root must draw the slab")
        let scale = CGFloat(bitmap.pixelsWide) / host.bounds.width
        // The shadow is never darker than its own colour; a filled band would be solid.
        let shadow = SlabChecks.resolved(Theme.slabShadow, dark: dark).alphaComponent + 0.03
        let firstRow = Int((face.maxY + Theme.Size.slabLip + 2) * scale)
        var darkest: CGFloat = 0
        for y in stride(from: firstRow, to: bitmap.pixelsHigh, by: 3) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 4) {
                darkest = max(darkest, bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 1)
            }
        }
        #expect(darkest <= shadow, "\(name): under the lip there is no more than the slab's shadow (\(darkest))")
        guard pastShadow else { return }
        #expect(host.bounds.height > face.maxY + Self.shadowReach,
                "\(name): the host must reach past the shadow to show what is below it (\(host.bounds.height), \(face.maxY))")
        let row = bitmap.pixelsHigh - 1
        let clear = (0..<bitmap.pixelsWide).allSatisfy { x in (bitmap.colorAt(x: x, y: row)?.alphaComponent ?? 1) < 0.01 }
        #expect(clear, "\(name): retained window space must be transparent")
    }

    private func renderRetainedWindowTransitions(model: TrackerModel, auth: ProofModel, appearance: AppAppearance) throws {
        let host = NSHostingView(rootView: AnyView(EmptyView()))
        host.sizingOptions = [.intrinsicContentSize]
        // The failing native sequence was a window kept at the height of a taller section
        // while a shorter one was shown. Journey and Me share one slab height (their section,
        // the tab bar under its rule, and the lip), taller than this fixture's Today. Keep
        // that same window throughout; never fit it to the new section.
        let retained = Theme.Size.wideSectionHeight + Theme.Size.rule + Theme.Size.tabBarHeight + Theme.Size.slabLip
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 420, height: retained), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        let screens: [(section: TrackerSection, journey: JourneyMode)] = [(.journey, .calendar), (.me, .path), (.today, .path), (.me, .path)]
        for preference in AppearancePreference.allCases {
            appearance.preference = preference
            for screen in screens {
                host.rootView = AnyView(
                    TrackerPopup(model: model, auth: auth, appearance: appearance, section: screen.section, journey: screen.journey)
                        .id(screen.section)
                )
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                host.layoutSubtreeIfNeeded()
                #expect(host.bounds.height == retained, "Retain the taller window, not a content-sized test render")
                if screen.section == .journey {
                    // Exercise the calendar's scrolled Activity list, not just its first
                    // rows; no screen events or OS settings are changed.
                    var didScroll = false
                    func scrollToEnd(_ view: NSView) {
                        if let scroll = view as? NSScrollView, let document = scroll.documentView {
                            document.scroll(NSPoint(x: 0, y: document.bounds.maxY))
                            scroll.reflectScrolledClipView(scroll.contentView)
                            didScroll = didScroll || scroll.contentView.bounds.minY > 0
                        }
                        view.subviews.forEach(scrollToEnd)
                    }
                    scrollToEnd(host)
                    host.layoutSubtreeIfNeeded()
                    #expect(didScroll, "The calendar fixture must exercise a scrolled viewport")
                }
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let name = "retained-\(screen.section.rawValue)-\(preference.rawValue)"
                let dark = Theme.isDark(window.effectiveAppearance)
                try assertSlab(bitmap, host: host, name: name, dark: dark)
                // Today is shorter than the retained window: what is left under its lip holds
                // only the slab's shadow, which reaches further than the window does here.
                if screen.section == .today {
                    let face = try #require(SlabChecks.face(in: host))
                    #expect(face.maxY + Theme.Size.slabLip < retained - 8, "\(name): Today must leave retained space to check (\(face.maxY))")
                    try assertTransparentBelowSlab(bitmap, host: host, name: name, dark: dark, pastShadow: false)
                }
            }
        }
    }

    /// `prepare` runs once the content is hosted, before the renders: an interaction such
    /// as the probe's Extras-row toggle, which needs the live view to receive it.
    private func renderLiveModes<Content: View>(_ content: Content, name: String, appearance: AppAppearance,
                                                surface: Surface = .slab, prepare: (@MainActor () -> Void)? = nil) throws {
        // Changing preference on a retained window tests native live propagation.
        do {
            let host = NSHostingView(rootView: content
                .environment(\.trackerReduceMotionOverride, prepare == nil ? nil : true))
            // MenuBarExtra's retained native size must not be silently clamped
            // to this test host's inferred maximum content size.
            host.sizingOptions = [.intrinsicContentSize]
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 420, height: 640), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            defer { window.close() }
            if let prepare {
                host.layoutSubtreeIfNeeded()
                prepare()
            }
            for preference in [AppearancePreference.light, .dark, .system] {
                appearance.preference = preference
                let size = host.fittingSize
                // Reproduce a host taller than the content, by more than the slab's shadow
                // reaches. Do NOT resize to fittingSize: that hid MenuBarExtra's
                // retained-height bands.
                let oversized = surface == .slab
                let hostHeight = ceil(size.height) + (oversized ? ceil(Self.shadowReach) + 12 : 0)
                window.setContentSize(NSSize(width: size.width, height: hostHeight))
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                host.layoutSubtreeIfNeeded()
                if oversized {
                    #expect(host.bounds.height == hostHeight, "Keep the oversized test window so gaps cannot be hidden by resizing")
                }
                window.displayIfNeeded()
                #expect(window.appearance == nil)
                #expect(window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == NSApplication.shared.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]))
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                // System follows this Mac: whichever appearance it resolved to must be drawn.
                let dark = Theme.isDark(window.effectiveAppearance)
                switch surface {
                case .slab:
                    try assertSlab(bitmap, host: host, name: name, dark: dark)
                    try assertTransparentBelowSlab(bitmap, host: host, name: name, dark: dark)
                case .opaque:
                    assertFilledEdges(bitmap, name: name)
                    let pixel = try #require(SlabChecks.pixel(bitmap, at: CGPoint(x: 1, y: 1), in: host))
                    #expect(pixel.alphaComponent > 0.99, "\(name): popover surface must be opaque")
                    #expect(SlabChecks.distance(pixel, SlabChecks.resolved(Theme.ground, dark: dark)) < SlabChecks.tolerance,
                            "\(name): \(dark ? "Dark" : "Light") surface (\(SlabChecks.describe(pixel)))")
                }
                if preference != .system, let output = ProcessInfo.processInfo.environment["DAILY_CHALLENGE_SNAPSHOT_DIR"] {
                    let directory = URL(fileURLWithPath: output)
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    let png = try #require(bitmap.representation(using: .png, properties: [:]))
                    try png.write(to: directory.appendingPathComponent("\(name)-\(preference.rawValue).png"))
                }
            }
        }
    }
}

/// What the suites that draw the production root read off a render of the slab.
@MainActor
enum SlabChecks {
    /// How far a sampled pixel may be from a theme colour, per channel: the render passes
    /// through the display's colour space, in eight bits, on its way back to sRGB.
    static let tolerance: CGFloat = 0.02

    /// The slab's face, without its lip, in `root`'s coordinates from its top left: found by
    /// the marker the production slab carries (`SlabMarkerView`), or nil where none is drawn.
    static func face(in root: NSView) -> CGRect? {
        var found: CGRect?
        func walk(_ view: NSView) {
            if found == nil, view is SlabMarkerView { found = view.convert(view.bounds, to: root) }
            view.subviews.forEach(walk)
        }
        walk(root)
        guard let found, !root.isFlipped else { return found }
        return CGRect(x: found.minX, y: root.bounds.height - found.maxY, width: found.width, height: found.height)
    }

    /// A point on the bare ground of every screen: in the header's leading padding, clear of
    /// the slab's edge and its corner.
    static func groundPoint(_ face: CGRect) -> CGPoint {
        CGPoint(x: face.minX + Theme.Size.sectionHorizontal / 2, y: face.minY + Theme.Size.headerHeight / 2)
    }

    /// One of the tab bar's tabs on a signed-in slab: equal widths, Theme.Size.tab high, in
    /// the bar at the foot of the face, 14 pt in from its sides and 8 pt apart (TabBar).
    static func tab(_ index: Int, on face: CGRect) -> CGRect {
        let sidePadding: CGFloat = 14, spacing: CGFloat = 8
        let count = CGFloat(TrackerSection.allCases.count)
        let width = (face.width - 2 * sidePadding - (count - 1) * spacing) / count
        return CGRect(x: face.minX + sidePadding + CGFloat(index) * (width + spacing),
                      y: face.maxY - (Theme.Size.tabBarHeight + Theme.Size.tab) / 2, width: width, height: Theme.Size.tab)
    }

    /// The pixel at a point of `root`, measured from its top left, in sRGB. cacheDisplay draws
    /// in the display's colour space, which the bitmap names, but `colorAt` hands the values
    /// back labelled as calibrated RGB: they are read as the bitmap's own space instead, or a
    /// saturated colour such as the accent would come back shifted.
    static func pixel(_ bitmap: NSBitmapImageRep, at point: CGPoint, in root: NSView) -> NSColor? {
        let scale = CGFloat(bitmap.pixelsWide) / root.bounds.width
        let x = min(bitmap.pixelsWide - 1, max(0, Int(point.x * scale)))
        let y = min(bitmap.pixelsHigh - 1, max(0, Int(point.y * scale)))
        guard let color = bitmap.colorAt(x: x, y: y), color.numberOfComponents == 4,
              bitmap.colorSpace.numberOfColorComponents == 3 else { return nil }
        var parts = [CGFloat](repeating: 0, count: 4)
        color.getComponents(&parts)
        return NSColor(colorSpace: bitmap.colorSpace, components: parts, count: 4).usingColorSpace(.sRGB)
    }

    /// A theme colour as one appearance draws it, in sRGB.
    static func resolved(_ color: Color, dark: Bool) -> NSColor {
        var resolved = NSColor.clear
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            resolved = NSColor(color).usingColorSpace(.sRGB) ?? .clear
        }
        return resolved
    }

    /// The largest difference between two colours' red, green and blue.
    static func distance(_ a: NSColor, _ b: NSColor) -> CGFloat {
        max(abs(a.redComponent - b.redComponent), abs(a.greenComponent - b.greenComponent), abs(a.blueComponent - b.blueComponent))
    }

    /// A pixel's red, green, blue and alpha, for a failure message.
    static func describe(_ color: NSColor) -> String {
        [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent]
            .map { String(format: "%.3f", Double($0)) }.joined(separator: " ")
    }
}
