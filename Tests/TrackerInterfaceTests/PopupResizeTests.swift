import AppKit
import SwiftUI
import Testing
@testable import ChallengeSyncKit
@testable import DailyChallengeProof

/// The production root in the production popup panel (PopupPanel). Never ordered on
/// screen; offline fixture auth only. The real popup is checked with the probe
/// (docs/appearance-verification.md#real-popup-probe); this keeps its geometry from
/// regressing: macOS 27's MenuBarExtra sized its window from the root's minimum size
/// (298 x 10 pt) and filled it with a system backdrop, cutting the slab on both sides.
@Suite(.serialized) @MainActor
struct PopupResizeTests {
    private let margin = PopupPanel.margin
    private let width = Theme.Size.panelWidth

    private func fixture(_ body: (TrackerModel, ProofModel, AppAppearance, URL) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "PopupResizeTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let previous = NSApplication.shared.appearance
        defer {
            NSApplication.shared.appearance = previous
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let now = ISO8601DateFormatter().date(from: "2026-10-08T12:00:00Z")!
        let model = TrackerModel(directory: directory, clock: { now })
        let auth = ProofModel(fixtureOwnerID: nil, directory: directory)
        try await body(model, auth, AppAppearance(defaults: defaults), directory)
    }

    private func settle(_ panel: NSPanel, _ seconds: TimeInterval) async throws {
        try await Task.sleep(for: .seconds(seconds))
        panel.contentView?.layoutSubtreeIfNeeded()
    }

    /// Goes on settling until `done`, for at most `seconds`. The other suites of this target run
    /// on the main actor at the same time (one draws every screen for several seconds): the
    /// slab's animation and the fit that follows it then finish late, and a fixed wait fails on
    /// a busy Mac though the popup does what it should.
    private func settle(_ panel: NSPanel, upTo seconds: TimeInterval, until done: () -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(seconds))
        while !done(), clock.now < deadline { try await settle(panel, 0.05) }
    }

    /// The minimum size MenuBarExtra sized its window from: it must be the slab's width.
    @Test func popupRootReportsTheSheetWidth() async throws {
        try await fixture { model, auth, appearance, _ in
            // The window minimum a hosting view derives from the root, as MenuBarExtra's did.
            let host = NSHostingView(rootView: TrackerPopup(model: model, auth: auth, appearance: appearance))
            host.sizingOptions = [.minSize]
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 300), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            host.updateConstraintsForSubtreeIfNeeded()
            #expect(abs(window.contentMinSize.width - width) < 0.5, "A zero minimum width let the window shrink to 298 pt")
        }
    }

    @Test func panelIsTransparentAndFitsTheSlabWithoutClipping() async throws {
        try await fixture { model, auth, appearance, directory in
            let panel = PopupPanel(content: TrackerPopup(model: model, auth: auth, appearance: appearance))
            defer { panel.close() }
            panel.setFrameTopLeftPoint(CGPoint(x: 200, y: 1000))
            let top = panel.frame.maxY
            try await settle(panel, 0.4)

            #expect(!panel.isOpaque, "The panel must be transparent outside the slab")
            #expect(panel.backgroundColor == .clear)
            #expect(!panel.hasShadow, "The slab casts its own shadow; a window shadow would lag the animation")
            #expect(panel.foreignMaterials.isEmpty,
                    "The slab is solid: no system material may sit in the window")
            try expectFitted(panel, top: top, name: "sign-in")

            // The window's own drawing: the slab is solid, so cacheDisplay shows it as it is.
            let host = try #require(panel.contentView)
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let face = try #require(SlabChecks.face(in: host))
            @MainActor func alpha(_ x: CGFloat, _ yFromTop: CGFloat) -> CGFloat {
                SlabChecks.pixel(bitmap, at: CGPoint(x: x, y: yFromTop), in: host)?.alphaComponent ?? 1
            }
            let ground = try #require(SlabChecks.pixel(bitmap, at: SlabChecks.groundPoint(face), in: host))
            #expect(ground.alphaComponent > 0.99, "The slab is opaque: no desktop shows through")
            #expect(SlabChecks.distance(ground, SlabChecks.resolved(Theme.ground, dark: Theme.isDark(panel.effectiveAppearance))) < SlabChecks.tolerance,
                    "The slab is the ground's colour (\(SlabChecks.describe(ground)))")
            #expect(alpha(face.midX, face.maxY + Theme.Size.slabLip / 2) > 0.99, "The lip under the face is solid")
            #expect(alpha(2, 2) < 0.01 && alpha(host.bounds.width - 2, 2) < 0.01, "Transparent beside the slab's top corners")
            #expect(alpha(margin + width / 2, host.bounds.height - 2) < 0.01, "Transparent at the bottom of the shadow margin")
            // The shadow falls below the slab: darker under its lip than above its top edge.
            #expect(alpha(margin + width / 2, host.bounds.height - margin + 12) > alpha(margin + width / 2, 2) + 0.02,
                    "The slab's shadow falls below it")

            // Signed in: Today, Journey in each of its views and Me keep the full 420 pt slab
            // (a header once overflowed it by 5 pt), with the tab bar inside it.
            let owner = UUID()
            let signedIn = ProofModel(fixtureOwnerID: owner, directory: directory)
            model.activate(ownerID: owner)
            model.startChallenge(on: model.now)
            let wide = Theme.Size.wideSectionHeight + Theme.Size.rule + Theme.Size.tabBarHeight
            let screens: [(section: TrackerSection, journey: JourneyMode)] =
                [(.today, .path), (.journey, .path), (.journey, .calendar), (.journey, .badges), (.me, .path)]
            for screen in screens {
                let sectionPanel = PopupPanel(content: TrackerPopup(model: model, auth: signedIn, appearance: appearance,
                                                                    section: screen.section, journey: screen.journey))
                defer { sectionPanel.close() }
                sectionPanel.setFrameTopLeftPoint(CGPoint(x: 200, y: 1000))
                try await settle(sectionPanel, 0.4)
                let name = screen.section == .journey ? "Journey, \(screen.journey.rawValue)" : screen.section.rawValue
                try expectFitted(sectionPanel, top: 1000, name: name)
                // One height for Journey and Me, so switching between them never resizes.
                // Today sizes to its content.
                if screen.section != .today {
                    let slab = try #require(sectionPanel.slabFrame)
                    #expect(abs(slab.height - wide) < 0.5, "\(name): the shared section over the tab bar (\(slab.height))")
                }
            }
        }
    }

    @Test func panelGrowsBeforeAndShrinksAfterTheAnimatedSheet() async throws {
        try await fixture { model, auth, appearance, _ in
            let panel = PopupPanel(content: TrackerPopup(model: model, auth: auth, appearance: appearance))
            defer { panel.close() }
            panel.setFrameTopLeftPoint(CGPoint(x: 200, y: 1000))
            let top = panel.frame.maxY
            try await settle(panel, 0.4)
            let signInHeight = panel.frame.height

            // Growing: the window is enlarged first, so the animating slab is never clipped.
            auth.authStep = .createAccount
            try await settle(panel, 0.08)
            let grown = panel.frame.height
            #expect(grown > signInHeight, "Create account is taller: the window grows before the animation")
            #expect(abs(panel.frame.maxY - top) < 0.5, "The top edge stays under the menu bar")
            try await settle(panel, 0.5)
            try expectFitted(panel, top: top, name: "create account")

            // Shrinking: the window keeps its height while the slab animates, then fits.
            auth.authStep = .signIn
            try await settle(panel, 0.08)
            #expect(abs(panel.frame.height - grown) < 0.5, "Mid-animation the window still holds the taller slab")
            try await settle(panel, 0.6)
            try await settle(panel, upTo: 20) { abs(panel.frame.height - signInHeight) < 1 }
            #expect(abs(panel.frame.height - signInHeight) < 1, "After the animation the window fits the shorter slab")
            #expect(abs(panel.frame.maxY - top) < 0.5)
            try expectFitted(panel, top: top, name: "sign-in again")
        }
    }

    @Test func panelOpensUnderTheStatusItemInsideTheScreen() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let item = CGRect(x: 900, y: 875, width: 32, height: 25)
        let frame = PopupPanel.frame(contentHeight: 500, anchor: item, visibleFrame: visible)
        #expect(frame.minX + margin == item.minX, "The slab's left edge is under the item")
        #expect(frame.maxY == visible.maxY, "The window starts at the menu bar")
        #expect(frame.height == Theme.Size.menuBarGap + 500 + margin, "The slab sits 8 pt under it")
        #expect(frame.width == width + 2 * margin)
        let right = PopupPanel.frame(contentHeight: 500, anchor: CGRect(x: 1400, y: 875, width: 32, height: 25), visibleFrame: visible)
        #expect(right.minX + margin + width == visible.maxX - 8, "Near the right edge the slab stays on screen")
        let left = PopupPanel.frame(contentHeight: 500, anchor: CGRect(x: -4, y: 875, width: 32, height: 25), visibleFrame: visible)
        #expect(left.minX + margin == 8)
    }

    /// The slab may be no taller than the screen it opened on has room for under the menu
    /// bar. A section taller than that scrolls inside the slab, so the tab bar is never
    /// pushed off the screen. A test host or a render has no such room and caps nothing.
    @Test func slabIsHeldToTheRoomItsScreenHas() async throws {
        let item = CGRect(x: 900, y: 949, width: 32, height: 33)
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 949)
        let chrome = Theme.Size.menuBarGap + PopupPanel.bottomInset
        #expect(PopupPanel.slabLimit(anchor: item, visibleFrame: screen) == screen.height - chrome,
                "From 8 pt under the menu bar to 8 pt above the bottom of the usable area")
        let aboveDock = CGRect(x: 0, y: 76, width: 1512, height: 873)
        #expect(PopupPanel.slabLimit(anchor: item, visibleFrame: aboveDock) == aboveDock.height - chrome, "A Dock takes its height off")
        #expect(PopupPanel.slabLimit(anchor: CGRect(x: 100, y: 300, width: 32, height: 24), visibleFrame: CGRect(x: 0, y: 0, width: 480, height: 300)) == 320,
                "Never under 320 pt, however small the screen")

        try await fixture { model, _, appearance, directory in
            let owner = UUID()
            let auth = ProofModel(fixtureOwnerID: owner, directory: directory)
            model.activate(ownerID: owner)
            model.startChallenge(on: model.now)
            let panel = PopupPanel(content: TrackerPopup(model: model, auth: auth, appearance: appearance))
            defer { panel.close() }
            panel.setFrameTopLeftPoint(CGPoint(x: 200, y: 1000))
            try await settle(panel, 0.4)
            // A scroll view whose content is taller than what it shows.
            @MainActor func scrolling() -> [NSScrollView] {
                var found: [NSScrollView] = []
                func walk(_ view: NSView) {
                    if let scroll = view as? NSScrollView, let document = scroll.documentView,
                       document.frame.height > scroll.contentView.bounds.height + 1 { found.append(scroll) }
                    view.subviews.forEach(walk)
                }
                if let root = panel.contentView { walk(root) }
                return found
            }
            let limit: CGFloat = 480
            let natural = try #require(panel.contentHeight)
            #expect(natural > limit + 100, "Today is taller than the room this test gives it (\(natural))")
            #expect(scrolling().isEmpty, "With no limit the slab shows the whole of Today")

            panel.room.slabLimit = limit
            try await settle(panel, upTo: 20) {
                guard let content = panel.contentHeight, let face = panel.slabFrame else { return false }
                return abs(content - limit) < 1 && abs(face.height + Theme.Size.slabLip - content) < 0.5
            }
            #expect(abs((panel.contentHeight ?? 0) - limit) < 1, "The slab, lip included, stops at its room (\(panel.contentHeight ?? 0))")
            try expectFitted(panel, top: 1000, name: "Today, held")
            #expect(!scrolling().isEmpty, "The rest of Today scrolls inside the slab")
            // The tab bar still stands at the foot of the shorter slab: Today's tab is the chosen one.
            let host = try #require(panel.contentView)
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let tab = SlabChecks.tab(0, on: try #require(SlabChecks.face(in: host)))
            let fill = try #require(SlabChecks.pixel(bitmap, at: CGPoint(x: tab.minX + 10, y: tab.midY), in: host))
            #expect(SlabChecks.distance(fill, SlabChecks.resolved(Theme.tint, dark: Theme.isDark(panel.effectiveAppearance))) < SlabChecks.tolerance,
                    "The tab bar rides the foot of the held slab (\(SlabChecks.describe(fill)))")

            // Growing back: the window is enlarged at once and the slab follows it.
            panel.room.slabLimit = nil
            try await settle(panel, upTo: 20) {
                guard let content = panel.contentHeight, let face = panel.slabFrame else { return false }
                return content > limit + 100 && abs(face.height + Theme.Size.slabLip - content) < 0.5
            }
            #expect((panel.contentHeight ?? 0) > limit + 100, "With the room back the slab shows the whole of Today again")
            try expectFitted(panel, top: 1000, name: "Today, released")
        }
    }

    /// The developer probe never runs without its variable, nor in the production bundle.
    @Test func popupProbeIsInertInNormalUse() {
        let probe = ["DAILY_CHALLENGE_POPUP_PROBE": "/tmp/probe", "DAILY_CHALLENGE_POPUP_PROBE_SCREEN": "journey-calendar",
                     "DAILY_CHALLENGE_POPUP_PROBE_APPEARANCE": "dark", "DAILY_CHALLENGE_POPUP_PROBE_STEPS": "me,Today,extras,nonsense"]
        #expect(PopupProbe(environment: [:], bundleID: "app.daily-challenge.popup-probe") == nil)
        #expect(PopupProbe(environment: probe, bundleID: PopupProbe.productionBundleID) == nil)
        let isolated = PopupProbe(environment: probe, bundleID: "app.daily-challenge.popup-probe")
        #expect(isolated?.screen == .journeyCalendar && isolated?.appearance == .dark
                && isolated?.steps == [.section(.me), .section(.today), .extras])
        // The old History screen is Journey's calendar.
        #expect(isolated?.section == .journey && isolated?.journey == .calendar)
    }

    /// The slab's face is 420 pt wide, 8 pt under the window's top edge, with its lip under
    /// it, and both lie inside the window with the shadow margin to the sides and below.
    /// Clicks on the face and the lip are the popup's; the margin around them is not.
    private func expectFitted(_ panel: PopupPanel, top: CGFloat, name: String) throws {
        let face = try #require(panel.slabFrame, "\(name): one slab")
        let lip = Theme.Size.slabLip
        let size = panel.frame.size
        #expect(abs(size.width - (width + 2 * margin)) < 0.5, "\(name): window width")
        #expect(abs(face.width - width) < 0.5 && abs(face.minX - margin) < 0.5, "\(name): the slab is 420 pt and uncut")
        #expect(abs(size.height - face.maxY - Theme.Size.menuBarGap) < 0.5, "\(name): the slab starts 8 pt under the window's top edge")
        // AppKit keeps window heights whole points; a half-point slab leaves 0.5 pt below.
        #expect(abs(face.minY - lip - margin) <= 1, "\(name): the lip and the shadow margin fit under the face (\(face.minY))")
        let content = try #require(panel.contentHeight, "\(name): the slab reported its height")
        #expect(abs(content - (face.height + lip)) < 0.5, "\(name): the window is fitted to the face and its lip")
        #expect(abs(panel.frame.maxY - top) < 0.5, "\(name): top edge anchored")
        #expect(panel.isOnSlab(CGPoint(x: face.midX, y: face.midY)), "\(name): the face is on the slab")
        #expect(panel.isOnSlab(CGPoint(x: face.midX, y: face.minY - lip / 2)), "\(name): the lip is on the slab")
        #expect(!panel.isOnSlab(CGPoint(x: margin / 2, y: face.midY)), "\(name): the margin beside the slab is not")
        #expect(!panel.isOnSlab(CGPoint(x: face.midX, y: margin / 2)), "\(name): the shadow margin under the lip is not")
    }
}
