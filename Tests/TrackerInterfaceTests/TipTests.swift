import AppKit
import ChallengeCore
import ChallengeSyncKit
import SwiftUI
import Testing
@testable import DailyChallengeProof

@MainActor private final class QuietWaterCenter: WaterNotificationCenter {
    func permission() async -> WaterNotificationPermission { .allowed }
    func requestPermission() async throws {}
    func cancel() {}
    func schedule(at date: Date, timeZone: TimeZone) async throws {}
}

/// Me's "?" and "i" keys open a tip inside the popup, and the tip's arrow points at the key
/// that was pressed. Before, the "?" beside Reminders opened nothing, and the widget row's
/// popover pointed at the middle of the row (the owner's screenshots, 31 December 2026).
@MainActor @Suite(.serialized) struct TipTests {
    // MARK: Where the bubble stands

    @Test func theArrowPointsAtTheKeyAndTheBubbleKeepsInsideItsRoom() {
        let room = CGSize(width: Theme.Size.panelWidth, height: Theme.Size.wideSectionHeight)
        // The "i" at the end of a row low in Me: the bubble stands above, the arrow over the key.
        let end = TipPlace(key: CGRect(x: 384, y: 430, width: 16, height: 16), room: room)
        #expect(end.above)
        #expect(end.x + end.arrowX == 392)
        #expect(end.tipY == 430 - TipPlace.gap)
        #expect(end.x >= TipPlace.margin && end.x + end.width <= room.width - TipPlace.margin)
        // The "?" beside a title high in Me: the bubble stands below.
        let title = TipPlace(key: CGRect(x: 143, y: 180, width: 14, height: 14), room: room)
        #expect(!title.above)
        #expect(title.x + title.arrowX == 150)
        #expect(title.tipY == 194 + TipPlace.gap)
        // A key in the middle carries the bubble centred on it.
        let middle = TipPlace(key: CGRect(x: 200, y: 400, width: 20, height: 20), room: room)
        #expect(middle.x == 60 && middle.arrowX == 150)
        // A key at the very side: the bubble keeps in the room and the arrow off its round corner.
        for x in [0, 2, 404, 418] as [CGFloat] {
            let side = TipPlace(key: CGRect(x: x, y: 300, width: 2, height: 10), room: room)
            #expect(side.x >= TipPlace.margin && side.x + side.width <= room.width - TipPlace.margin)
            #expect(side.arrowX >= TipPlace.radius + TipPlace.arrow.width / 2)
            #expect(side.arrowX <= side.width - TipPlace.radius - TipPlace.arrow.width / 2)
        }
        // A bubble taller than the room above its key is held inside the room.
        #expect(end.top(height: 200) == 430 - TipPlace.gap - 200)
        #expect(end.top(height: 500) == TipPlace.margin)
        #expect(title.top(height: 200) == 194 + TipPlace.gap)
        #expect(title.top(height: 500) == room.height - TipPlace.margin - 500)
        // A room narrower than a bubble gets a narrower bubble.
        let narrow = TipPlace(key: CGRect(x: 100, y: 10, width: 10, height: 10), room: CGSize(width: 200, height: 300))
        #expect(narrow.width == 200 - 2 * TipPlace.margin && narrow.x == TipPlace.margin)
    }

    @Test func oneTipIsOpenAtATimeAndASecondPressPutsItAway() {
        let desk = TipDesk()
        let widget = MacWidgetSettings.tip
        let reminders = WaterReminderSettingsView.tip(timeZone: TimeZone(identifier: "Europe/Jersey")!)
        #expect(widget.id != reminders.id)
        desk.toggle(widget)
        #expect(desk.open == widget.id)
        desk.toggle(reminders)
        #expect(desk.open == reminders.id)
        desk.toggle(reminders)
        #expect(desk.open == nil)
    }

    /// What the tips say has not changed: the widget's three steps, and the reminders' notes,
    /// which VoiceOver also reads as the key's hint.
    @Test func theTipsSayWhatTheRowsExplained() {
        #expect(MacWidgetSettings.tip.title == "Today on your desktop")
        #expect(MacWidgetSettings.tip.notes.count == 3)
        let zone = TimeZone(identifier: "America/New_York")!
        let reminders = WaterReminderSettingsView.tip(timeZone: zone)
        #expect(reminders.title == "Water reminders")
        #expect(reminders.notes.first?.hasPrefix("Times are New York time") == true)
        #expect(reminders.notes.joined(separator: " ") == WaterReminderSettingsView.details(timeZone: zone))
        for phrase in ["just one Mac", "does not sync", "duplicates", "running and awake", "System Settings > Notifications"] {
            #expect(reminders.spoken.contains(phrase), "\(phrase) is missing")
        }
    }

    // MARK: The popup, as drawn

    /// The production root on Me, in a window. A key's press is posted as the key's own action
    /// (a hidden window takes no clicks); what is checked is measured from the pixels: the
    /// bubble keeps inside the slab, and the arrow's tip stands over the middle of the key,
    /// 3 pt from it. Set DAILY_CHALLENGE_SNAPSHOT_DIR to keep the pictures.
    @Test func aTipOpensInMeWithItsArrowAtTheKeyThatWasPressed() async throws {
        let suite = "tip-tests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let previous = NSApplication.shared.appearance
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            NSApplication.shared.appearance = previous
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let clock = PopupProbe.Clock(ISO8601DateFormatter().date(from: "2026-10-08T12:00:00Z")!)
        let owner = UUID()
        let model = TrackerModel(directory: directory, clock: { clock.now })
        model.activate(ownerID: owner)
        PopupProbe.seedHistory(model, clock: clock)
        let reminders = WaterReminderController(defaults: defaults, center: QuietWaterCenter(), wording: .mac, clock: { clock.now })
        model.reminders = reminders
        model.refreshReminders()
        await reminders.settle()
        let auth = ProofModel(fixtureOwnerID: owner, directory: directory)
        let appearance = AppAppearance(defaults: defaults)
        let scale: CGFloat = 2
        let host = NSHostingView(rootView: TrackerPopup(model: model, auth: auth, appearance: appearance, section: .me)
            .environment(SoftwareUpdates(fixtureAvailableVersion: nil))
            .environment(\.displayScale, scale))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 420, height: 640),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        func settle() {
            for _ in 0..<2 {
                window.setContentSize(host.fittingSize)
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            }
            window.displayIfNeeded()
        }
        func press(_ tip: Tip) {
            NotificationCenter.default.post(name: PopupProbe.toggleTip, object: tip.id)
            settle()
        }
        let widget = MacWidgetSettings.tip, water = WaterReminderSettingsView.tip(timeZone: model.dates.timeZone)

        for preference in [AppearancePreference.light, .dark] {
            appearance.preference = preference
            settle()
            let face = try #require(SlabChecks.face(in: host), "no slab")
            let closed = try Self.picture(of: host, scale: scale)
            try Self.keep(closed, as: "me-\(preference.rawValue)")

            for (tip, above) in [(widget, true), (water, false)] {
                press(tip)
                let open = try Self.picture(of: host, scale: scale)
                try Self.keep(open, as: "me-tip-\(tip.id)-\(preference.rawValue)")
                let found = try #require(Self.bubble(from: closed, to: open, scale: scale, above: above),
                                         "\(tip.id), \(preference.rawValue): no bubble with an arrow and a key was drawn")
                let name = "\(tip.id), \(preference.rawValue)"
                #expect(abs(found.arrowTip - found.key) <= 1, "\(name): the arrow's tip is \(found.arrowTip - found.key) pt beside its key")
                // Measured to the glyph's ink, which stands a point or two inside the key's own box.
                #expect(found.gap >= TipPlace.gap - 0.5 && found.gap <= TipPlace.gap + 4, "\(name): the arrow stands \(found.gap) pt from its key")
                #expect(abs(found.arrowHeight - TipPlace.arrow.height) <= 1.5, "\(name): the arrow is \(found.arrowHeight) pt tall")
                #expect(found.body.minX >= face.minX + TipPlace.margin - 0.5 && found.body.maxX <= face.maxX - TipPlace.margin + 0.5,
                        "\(name): the bubble leaves the slab: \(found.body) in \(face)")
                #expect(abs(found.body.width - TipPlace.width) <= 1, "\(name): the bubble is \(found.body.width) pt wide")
                #expect(found.body.minY >= face.minY + TipPlace.margin - 0.5 && found.body.maxY <= face.maxY, "\(name): the bubble leaves the slab")

                // The same press again puts it away, and the screen is as it was.
                press(tip)
                let again = try Self.picture(of: host, scale: scale)
                #expect(Self.changed(closed, again) == 0, "\(name): something stayed after the tip was put away")
            }

            // One at a time: a second key's tip takes the first one's place.
            press(widget)
            press(water)
            let both = try Self.picture(of: host, scale: scale)
            #expect(Self.bubble(from: closed, to: both, scale: scale, above: false) != nil, "\(preference.rawValue): the second tip did not replace the first")

            // Escape puts the tip away, and only the tip.
            let escape = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
            #expect(window.performKeyEquivalent(with: escape), "\(preference.rawValue): Escape was not taken by the open tip")
            settle()
            #expect(Self.changed(closed, try Self.picture(of: host, scale: scale)) == 0, "\(preference.rawValue): Escape left the tip open")
            #expect(!window.performKeyEquivalent(with: escape), "\(preference.rawValue): with no tip open, Escape is the popup's")

            // Me scrolled: a tip opens at its key where the key now stands, moves with it, and
            // goes away when its key leaves the section.
            let scroller = try #require(Self.scroller(in: host), "Me does not scroll")
            func scroll(to y: CGFloat) {
                scroller.contentView.scroll(to: CGPoint(x: 0, y: y))
                scroller.reflectScrolledClipView(scroller.contentView)
                settle()
            }
            scroll(to: 60)
            let scrolled = try Self.picture(of: host, scale: scale)
            #expect(Self.changed(closed, scrolled) > 0, "Me did not scroll")
            press(widget)
            let openScrolled = try Self.picture(of: host, scale: scale)
            let moved = try #require(Self.bubble(from: scrolled, to: openScrolled, scale: scale, above: true), "no tip at the scrolled key")
            #expect(abs(moved.arrowTip - moved.key) <= 1, "\(preference.rawValue): scrolled, the arrow's tip is \(moved.arrowTip - moved.key) pt beside its key")
            scroll(to: 0)
            let followed = try #require(Self.bubble(from: closed, to: try Self.picture(of: host, scale: scale), scale: scale, above: true),
                                        "the tip did not follow its key back")
            #expect(abs(followed.arrowTip - followed.key) <= 1 && abs(followed.body.maxY - moved.body.maxY - 60) <= 1,
                    "\(preference.rawValue): the tip did not move with its key: \(followed.body) after \(moved.body)")
            press(widget)
            // The "?" stands near the top: scrolled to the end, it is out of the section.
            press(water)
            let limit = scroller.documentView.map { $0.frame.height - scroller.contentView.bounds.height } ?? 0
            #expect(limit > 200, "Me scrolls only \(limit) pt: the Reminders key never leaves")
            scroll(to: limit)
            scroll(to: 0)
            #expect(Self.changed(closed, try Self.picture(of: host, scale: scale)) == 0,
                    "\(preference.rawValue): the tip stayed after its key was scrolled away (scrolled \(limit) pt)")
        }
    }

    // MARK: Measuring

    private static func picture(of host: NSView, scale: CGFloat) throws -> NSBitmapImageRep {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int((host.bounds.width * scale).rounded(.up)),
            pixelsHigh: Int((host.bounds.height * scale).rounded(.up)), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = host.bounds.size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return bitmap
    }

    private static func keep(_ bitmap: NSBitmapImageRep, as name: String) throws {
        guard let output = ProcessInfo.processInfo.environment["DAILY_CHALLENGE_SNAPSHOT_DIR"] else { return }
        let directory = URL(fileURLWithPath: output)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: directory.appendingPathComponent("\(name).png"))
    }

    /// For each row of pixels, the first and last pixel that differ between two pictures.
    private static func rows(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> [ClosedRange<Int>?] {
        guard a.pixelsWide == b.pixelsWide, a.pixelsHigh == b.pixelsHigh, let one = a.bitmapData, let two = b.bitmapData else { return [] }
        return (0..<a.pixelsHigh).map { y in
            var first: Int?, last: Int?
            for x in 0..<a.pixelsWide {
                let at = y * a.bytesPerRow + x * 4, other = y * b.bytesPerRow + x * 4
                let differs = (0..<4).contains { abs(Int(one[at + $0]) - Int(two[other + $0])) > 3 }
                if differs { first = first ?? x; last = x }
            }
            return first.flatMap { first in last.map { first...$0 } }
        }
    }

    /// Me's own scroll view: the innermost one in the popup.
    private static func scroller(in root: NSView) -> NSScrollView? {
        var found: NSScrollView?
        func walk(_ view: NSView) {
            if let scroll = view as? NSScrollView { found = scroll }
            view.subviews.forEach(walk)
        }
        walk(root)
        return found
    }

    private static func changed(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Int {
        rows(a, b).compactMap { $0 }.count
    }

    struct Bubble {
        /// The box without its arrow, in points from the picture's top left.
        let body: CGRect
        /// The middle of the arrow's tip and of the key, across.
        let arrowTip: CGFloat, key: CGFloat
        let arrowHeight: CGFloat
        /// Between the arrow's tip and the key.
        let gap: CGFloat
    }

    /// The bubble that appeared between two pictures: its box is every row changed across
    /// most of a bubble's width; beyond it, towards the key, come the arrow's rows, growing
    /// narrower, then rows where nothing changed, then the key, whose glyph filled in.
    private static func bubble(from closed: NSBitmapImageRep, to open: NSBitmapImageRep, scale: CGFloat, above: Bool) -> Bubble? {
        let rows = rows(closed, open)
        func width(_ y: Int) -> CGFloat { rows[y].map { CGFloat($0.count) / scale } ?? 0 }
        let wide = rows.indices.filter { width($0) > TipPlace.width * 0.8 }
        guard let top = wide.first, let bottom = wide.last else { return nil }
        let spans = wide.compactMap { rows[$0] }
        guard let left = spans.map(\.lowerBound).min(), let right = spans.map(\.upperBound).max() else { return nil }
        // Walk from the box towards the key.
        let step = above ? 1 : -1
        var y = (above ? bottom : top) + step
        var arrow: [Int] = []
        while rows.indices.contains(y), rows[y] != nil { arrow.append(y); y += step }
        var gap = 0
        while rows.indices.contains(y), rows[y] == nil { gap += 1; y += step }
        var key: [ClosedRange<Int>] = []
        while rows.indices.contains(y), let row = rows[y] { key.append(row); y += step }
        guard let tip = arrow.last.flatMap({ rows[$0] }), !key.isEmpty,
              let keyLeft = key.map(\.lowerBound).min(), let keyRight = key.map(\.upperBound).max() else { return nil }
        // The arrow narrows towards its tip.
        guard width(arrow[0]) > CGFloat(tip.count) / scale else { return nil }
        return Bubble(body: CGRect(x: CGFloat(left) / scale, y: CGFloat(top) / scale,
                                   width: CGFloat(right - left + 1) / scale, height: CGFloat(bottom - top + 1) / scale),
                      arrowTip: CGFloat(tip.lowerBound + tip.upperBound + 1) / 2 / scale,
                      key: CGFloat(keyLeft + keyRight + 1) / 2 / scale,
                      arrowHeight: CGFloat(arrow.count) / scale, gap: CGFloat(gap) / scale)
    }
}
