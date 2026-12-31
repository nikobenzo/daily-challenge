import AppKit
import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// Developer-only verification of the real menu-bar popup (docs/appearance-verification.md#real-popup-probe).
///
/// Ignored unless `DAILY_CHALLENGE_POPUP_PROBE` names a directory, and refused in the
/// production bundle (`app.daily-challenge.proof`), so an installed app never changes
/// behaviour. In probe mode the app runs on offline fixture models kept in that directory
/// (no Supabase client, Keychain, Sparkle, notifications or production data paths), clicks its
/// own status item at launch, writes the popup window's image and geometry to the
/// directory, then quits. The image is the WindowServer's composite of the popup window
/// alone (`screencapture -l`) when the launching terminal may record the screen, else the
/// window's own rendering (cacheDisplay, no permission).
/// Optional steps switch sections like the tab bar, or (`extras`, on Today with no extras)
/// click the slim Extras row so its add field drops down, and record the window and slab
/// frames on every display frame while the height animates, and, with screen recording, a
/// video of the tab bar while its selection flips or of the Extras row while it expands.
///
///     DAILY_CHALLENGE_POPUP_PROBE=<directory>                                  required
///     DAILY_CHALLENGE_POPUP_PROBE_SCREEN=sign-in|setup|today|today-extras|today-carryover|today-goals|
///                                        today-streak|today-done|journey|journey-calendar|journey-badges|me   (today)
///     DAILY_CHALLENGE_POPUP_PROBE_APPEARANCE=light|dark                        (light)
///     DAILY_CHALLENGE_POPUP_PROBE_STEPS=journey,me,today|extras|tip-desktop-widget|tip-water-reminders   (none)
///     DAILY_CHALLENGE_POPUP_PROBE_OPENING=1     also a video of the popup opening and closing
///
/// The welcome screens (scripts/test-first-launch.sh) leave the status item alone: they
/// report every window the launch opened and capture the welcome window, if any.
/// `welcome` is a new person (signed out), `welcome-signed-in` is signed in with no
/// challenge, `welcome-done` then starts the challenge to capture the celebration,
/// `welcome-existing` is signed in with a challenge and `welcome-upgraded` is signed out
/// with a challenge file already on this Mac; the last two must open no window at all.
///     DAILY_CHALLENGE_POPUP_PROBE_REDUCE_MOTION=1                              (system setting)
@MainActor
struct PopupProbe {
    enum Screen: String {
        case signIn = "sign-in", setup, today, todayExtras = "today-extras", todayCarryOver = "today-carryover"
        case todayGoals = "today-goals", todayStreak = "today-streak", todayDone = "today-done"
        case journey, journeyCalendar = "journey-calendar", journeyBadges = "journey-badges", me
        case welcome, welcomeSignedIn = "welcome-signed-in", welcomeDone = "welcome-done"
        case welcomeExisting = "welcome-existing", welcomeUpgraded = "welcome-upgraded"

        var isWelcome: Bool { rawValue.hasPrefix("welcome") }
        var signedIn: Bool { ![.signIn, .welcome, .welcomeUpgraded].contains(self) }
        var hasChallenge: Bool { ![.signIn, .setup, .welcome, .welcomeSignedIn, .welcomeDone].contains(self) }
        /// Day 12 with eleven days behind it, rather than Day 1.
        var hasHistory: Bool { [.todayStreak, .todayDone, .journey, .journeyCalendar, .journeyBadges, .me].contains(self) }
    }
    enum Step: Equatable {
        case section(TrackerSection)
        /// Clicks Today's Extras row (the empty-state one drops its add field down).
        case extras
        /// Presses the key of one of Me's tips: `tip-water-reminders`, `tip-desktop-widget`.
        case tip(String)

        init?(_ name: Substring) {
            if name.lowercased() == "extras" { self = .extras; return }
            if name.lowercased().hasPrefix("tip-") { self = .tip(String(name.lowercased().dropFirst(4))); return }
            guard let section = TrackerSection.allCases.first(where: { $0.rawValue.lowercased() == name.lowercased() }) else { return nil }
            self = .section(section)
        }
    }

    /// The probe's notification centre: permission is allowed, and nothing is ever asked or sent.
    @MainActor private final class SilentWaterCenter: WaterNotificationCenter {
        func permission() async -> WaterNotificationPermission { .allowed }
        func requestPermission() async throws {}
        func cancel() {}
        func schedule(at date: Date, timeZone: TimeZone) async throws {}
    }

    static let productionBundleID = "app.daily-challenge.proof"
    /// Switches the popup's section (object: TrackerSection) the way the tab bar does.
    static let selectSection = Notification.Name("DailyChallengePopupProbeSelectSection")
    /// Presses Today's last open goal (the reading) the way a person does: the fifth of five.
    static let finishDay = Notification.Name("DailyChallengePopupProbeFinishDay")
    /// Clicks Today's Extras row header the way a person does (also used by the interface fixtures).
    static let toggleExtrasRow = Notification.Name("DailyChallengePopupProbeToggleExtrasRow")
    /// Presses a day on Today's week strip (object: Date) the way a person does (used by the interface tests).
    static let openWeekDay = Notification.Name("DailyChallengePopupProbeOpenWeekDay")
    /// Presses a tip's key (object: the tip's id) the way a person does (also used by the interface tests).
    static let toggleTip = Notification.Name("DailyChallengePopupProbeToggleTip")
    static let current = PopupProbe(environment: ProcessInfo.processInfo.environment, bundleID: Bundle.main.bundleIdentifier)
    private static let defaultsSuite = "app.daily-challenge.popup-probe.defaults"

    let directory: URL
    let screen: Screen
    let appearance: AppearancePreference
    let steps: [Step]
    /// Fixture-only Reduce Motion for the welcome window; nil follows the system.
    let reduceMotion: Bool?
    var name: String { "\(screen.rawValue)-\(appearance.rawValue)\(reduceMotion == true ? "-reduce-motion" : "")" }

    init?(environment: [String: String], bundleID: String?) {
        guard let path = environment["DAILY_CHALLENGE_POPUP_PROBE"], !path.isEmpty,
              bundleID != Self.productionBundleID else { return nil }
        directory = URL(fileURLWithPath: path, isDirectory: true)
        screen = environment["DAILY_CHALLENGE_POPUP_PROBE_SCREEN"].flatMap(Screen.init) ?? .today
        appearance = environment["DAILY_CHALLENGE_POPUP_PROBE_APPEARANCE"].flatMap(AppearancePreference.init) ?? .light
        steps = (environment["DAILY_CHALLENGE_POPUP_PROBE_STEPS"] ?? "").split(separator: ",").compactMap(Step.init)
        reduceMotion = environment["DAILY_CHALLENGE_POPUP_PROBE_REDUCE_MOTION"] == "1" ? true : nil
    }

    var section: TrackerSection {
        switch screen {
        case .journey, .journeyCalendar, .journeyBadges: .journey
        case .me: .me
        default: .today
        }
    }

    var journey: JourneyMode {
        switch screen {
        case .journeyCalendar: .calendar
        case .journeyBadges: .badges
        default: .path
        }
    }

    /// The same offline fixtures as the committed renders: 8 October 2026 at noon,
    /// Day 1 with 900 ml (Day 3 for the carry-over, Day 12 for the screens with a history),
    /// in a fresh data folder inside the probe directory.
    func models() -> (auth: ProofModel, tracker: TrackerModel, appearance: AppAppearance, defaults: UserDefaults, directory: URL) {
        let data = directory.appendingPathComponent("data-\(name)", isDirectory: true)
        try? FileManager.default.removeItem(at: data)
        let clock = Clock(ISO8601DateFormatter().date(from: "2026-10-08T12:00:00Z")!)
        let owner = UUID(uuidString: "0F1C5000-0000-4000-8000-000000000001")!
        let auth = ProofModel(fixtureOwnerID: screen.signedIn ? owner : nil, directory: data)
        let tracker = TrackerModel(directory: data, clock: { clock.now })
        // An upgraded install: a challenge saved on this Mac by an account now signed out.
        tracker.activate(ownerID: screen == .welcomeUpgraded ? owner : auth.ownerID)
        if screen.hasHistory {
            Self.seedHistory(tracker, clock: clock, finishToday: screen == .todayDone)
        } else if screen.hasChallenge {
            let start = [.todayCarryOver, .todayGoals].contains(screen) ? Self.carryOverStart(clock.now) : clock.now
            tracker.startChallenge(on: start, timeZone: Challenge.legacyTimeZone)
            tracker.addWater()
            tracker.addWater()
        }
        if screen == .todayExtras { Self.seedExtras(tracker) }
        if screen == .todayCarryOver { Self.seedCarryOver(tracker, clock: clock) }
        if screen == .todayGoals { Self.seedGoals(tracker, clock: clock) }
        if screen == .welcomeUpgraded { tracker.activate(ownerID: nil) }
        let defaults = UserDefaults(suiteName: Self.defaultsSuite)!
        defaults.removePersistentDomain(forName: Self.defaultsSuite)
        let appearance = AppAppearance(defaults: defaults)
        appearance.preference = self.appearance
        // Me shows its Reminders row, as the app does, on a centre that asks and sends nothing.
        if screen == .me {
            tracker.reminders = WaterReminderController(defaults: defaults, center: SilentWaterCenter(), wording: .mac, clock: { clock.now })
            tracker.refreshReminders()
        }
        if let value = ProcessInfo.processInfo.environment["DAILY_CHALLENGE_POPUP_PROBE_COLOR"],
           let hex = Int(value, radix: 16) {
            appearance.customColor = AppColor(hex: hex)
        }
        return (auth, tracker, appearance, defaults, data)
    }

    /// Day 12: eleven finished days behind it (so an 11-day streak, three badges and Stage 2),
    /// three extras, and today 3,150 ml with the workout and the diet done. `finishToday`
    /// completes all but the reading, so the probe's last press starts the day-done scene.
    static func seedHistory(_ tracker: TrackerModel, clock: Clock, finishToday: Bool = false) {
        let today = clock.now
        clock.now = today.addingTimeInterval(-11 * 86_400)
        tracker.startChallenge(on: clock.now, timeZone: Challenge.legacyTimeZone)
        for day in 0..<11 {
            clock.now = today.addingTimeInterval(Double(day - 11) * 86_400)
            tracker.showToday()
            tracker.addWater(Challenge.Targets.standard.water.goal)
            for habit in [Challenge.Habit.workout, .walk, .bibleReading] { tracker.toggle(habit) }
            tracker.setDiet(.clean)
        }
        clock.now = today
        tracker.showToday()
        for title in ["Book the dentist", "Stretch", "Pack lunch"] { _ = tracker.addExtra(title) }
        func id(_ title: String) -> UUID { tracker.challenge!.allExtras.first { $0.title == title }!.id }
        _ = tracker.scheduleExtra(id("Stretch"), .every(1))
        _ = tracker.scheduleExtra(id("Pack lunch"), .weekdays([1, 2, 3, 4, 5]))
        tracker.toggleExtra(id("Stretch"))
        for _ in 0..<7 { tracker.addWater() }
        tracker.toggle(.workout)
        tracker.setDiet(.clean)
        guard finishToday else { return }
        tracker.addWater()
        tracker.addWater()
        tracker.toggle(.walk)
    }

    /// Three extras, one ticked: Today's Extras section in the same fixture as the renders.
    static func seedExtras(_ tracker: TrackerModel) {
        for title in ["Stretch for ten minutes", "No phone after 10 pm", "Journal one page"] { _ = tracker.addExtra(title) }
        if let first = tracker.activeExtras.first { tracker.toggleExtra(first.id) }
    }

    /// A settable fixture clock, so the carry-over seed can record on earlier days.
    final class Clock {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    static func carryOverStart(_ now: Date) -> Date { now.addingTimeInterval(-2 * 86_400) }

    /// Carry-over: two extras added two days earlier and still open, so Today marks them
    /// late; one done that day, so it shows only then; one added and done today.
    static func seedCarryOver(_ tracker: TrackerModel, clock: Clock) {
        let today = clock.now
        func id(_ title: String) -> UUID { tracker.challenge!.allExtras.first { $0.title == title }!.id }
        clock.now = carryOverStart(today); tracker.showToday()
        for title in ["Stretch for ten minutes", "Journal one page", "Call the dentist"] { _ = tracker.addExtra(title) }
        tracker.toggleExtra(id("Call the dentist"))
        clock.now = today; tracker.showToday()
        _ = tracker.addExtra("No phone after 10 pm")
        tracker.toggleExtra(id("No phone after 10 pm"))
    }

    /// Custom goals: Gym, Yoga, No sugar, Audiobook and 3,000 ml in 330 ml glasses from
    /// today (a Thursday), with a to-do carried over from the first day and three repeating
    /// extras (every day, ticked; weekdays; Thursdays).
    static func seedGoals(_ tracker: TrackerModel, clock: Clock) {
        let today = clock.now
        func id(_ title: String) -> UUID { tracker.challenge!.allExtras.first { $0.title == title }!.id }
        clock.now = carryOverStart(today); tracker.showToday()
        _ = tracker.addExtra("Book the dentist")
        clock.now = today; tracker.showToday()
        _ = tracker.setTargets(goalsFixture)
        for title in ["Stretch", "Pack lunch", "Call Mum"] { _ = tracker.addExtra(title) }
        _ = tracker.scheduleExtra(id("Stretch"), .every(1))
        _ = tracker.scheduleExtra(id("Pack lunch"), .weekdays([1, 2, 3, 4, 5]))
        _ = tracker.scheduleExtra(id("Call Mum"), .weekdays([4]))
        tracker.toggleExtra(id("Stretch"))
        tracker.toggle(.walk)
    }

    static let goalsFixture: Challenge.Targets = {
        var targets = Challenge.Targets.standard
        targets.water = Challenge.WaterTarget(goal: 3_000, glass: 330)
        targets.workout = Challenge.Target(name: "Gym", amount: 45, unit: .minutes, icon: "dumbbell")
        targets.walk = Challenge.Target(name: "Yoga", amount: 30, unit: .minutes, icon: "yoga")
        targets.diet = Challenge.Target(name: "No sugar")
        targets.bibleReading = Challenge.Target(name: "Audiobook", amount: 20, unit: .minutes, icon: "headphones")
        return targets
    }()

    // MARK: Run

    func run(_ popup: PopupController) async {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        writeMenuBarJug()
        try? await Task.sleep(for: .milliseconds(800))
        if ProcessInfo.processInfo.environment["DAILY_CHALLENGE_POPUP_PROBE_OPENING"] == "1" { await recordOpening(popup) }
        // The status item's own action, exactly as a click delivers it.
        popup.statusButton?.performClick(nil)
        let opening = await Self.motion(popup.panel, seconds: 0.3)
        guard popup.isOpen else { return finish(failure: "Clicking the status item did not open the popup.") }
        // A smaller screen than this one: the slab may be no taller than this, lip included.
        if let limit = ProcessInfo.processInfo.environment["DAILY_CHALLENGE_POPUP_PROBE_LIMIT"].flatMap(Double.init) {
            popup.panel.room.slabLimit = limit
        }
        try? await Task.sleep(for: .seconds(1.2))
        if screen == .todayDone {
            // The fifth goal, pressed with the popup open: swell, tuck, wipe, then the scene.
            let video = popup.panel.slabFrame.flatMap { slab in
                recordScreen(slab.offsetBy(dx: popup.panel.frame.minX, dy: popup.panel.frame.minY), to: "\(name)-scene")
            }
            if video != nil { try? await Task.sleep(for: .milliseconds(700)) }
            NotificationCenter.default.post(name: Self.finishDay, object: nil)
            try? await Task.sleep(for: .seconds(1.6))
            if let video { await Self.wait(for: video) }
        }
        await record(popup, as: name, opening: opening)
        var previous = section
        for step in steps where step != .section(previous) {
            let label: String
            let video: Process?
            let notification: Notification.Name
            var object: Any?
            switch step {
            case .section(let target):
                label = "\(name)-\(previous.rawValue.lowercased())-to-\(target.rawValue.lowercased())"
                video = recordTabBar(popup.panel, to: label)
                notification = Self.selectSection
                object = target
                previous = target
            case .extras:
                label = "\(name)-extras-expanded"
                video = recordExtrasRow(popup.panel, to: label)
                notification = Self.toggleExtrasRow
            case .tip(let id):
                label = "\(name)-tip-\(id)"
                video = nil
                notification = Self.toggleTip
                object = id
            }
            // Screen recording takes a moment to start; the change happens inside the video.
            if video != nil { try? await Task.sleep(for: .milliseconds(700)) }
            NotificationCenter.default.post(name: notification, object: object)
            let trace = await Self.trace(popup.panel, seconds: 1.2)
            if let video { await Self.wait(for: video) }
            await record(popup, as: label, trace: trace)
        }
        // Escape closes the popup, as a person would.
        popup.panel.cancelOperation(nil)
        let closing = await Self.motion(popup.panel, seconds: 0.4)
        if let data = try? JSONSerialization.data(withJSONObject: ["closing": closing, "visibleAfter": popup.panel.isVisible],
                                                  options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: directory.appendingPathComponent("\(name)-closing.json"))
        }
        finish(failure: popup.isOpen ? "Escape did not close the popup." : nil)
    }

    /// The welcome screens: what the launch opened, the welcome window, and for
    /// `welcome-done` the celebration after Start challenge and the window closing itself.
    func runWelcome(_ popup: PopupController, welcome: WelcomeController, tracker: TrackerModel) async {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? await Task.sleep(for: .seconds(1.5))
        var report: [String: Any] = ["macOS": ProcessInfo.processInfo.operatingSystemVersionString,
                                     "launchWindows": Self.windows(), "firstRun": "\(welcome.state.decision)"]
        if let window = welcome.window {
            report["capture"] = await capture(window, as: name)
            report["welcomeFrame"] = Self.rect(window.frame)
            report["statusItem"] = popup.statusButton?.window.map { Self.rect($0.frame) } ?? []
        }
        if screen == .welcomeDone, let window = welcome.window {
            // The welcome window's own button, then Start challenge in the popup it opened.
            welcome.model.openPopup(nil)
            try? await Task.sleep(for: .milliseconds(600))
            report["popupOpened"] = popup.isOpen
            tracker.startChallenge(on: tracker.now, timeZone: Challenge.legacyTimeZone)
            try? await Task.sleep(for: .seconds(1.1))
            _ = await capture(window, as: "\(name)-celebration")
            try? await Task.sleep(for: .seconds(ConfettiBurst.duration))
            _ = await capture(window, as: "\(name)-settled")
            let deadline = Date().addingTimeInterval(10)
            while welcome.window != nil, Date() < deadline { try? await Task.sleep(for: .milliseconds(100)) }
            report["closedItself"] = welcome.window == nil
            report["firstRunAfter"] = "\(welcome.state.decision)"
            report["windowsAfter"] = Self.windows()
        }
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: directory.appendingPathComponent("\(name).json"))
        }
        popup.close()
        try? await Task.sleep(for: .milliseconds(300))
        finish(failure: nil)
    }

    /// Every window the app has, visible or not, and whatever SwiftUI or AppKit opened.
    static func windows() -> [[String: Any]] {
        NSApp.windows.map { window in
            ["class": NSStringFromClass(type(of: window)), "title": window.title, "visible": window.isVisible,
             "frame": rect(window.frame), "level": window.level.rawValue]
        }
    }

    /// A window's WindowServer image, or its own rendering without screen recording.
    private func capture(_ window: NSWindow, as label: String) async -> String {
        let png = directory.appendingPathComponent("\(label).png")
        if await captureWindow(window, to: png) != nil { return "window-server" }
        guard let root = window.contentView?.superview ?? window.contentView,
              let cached = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { return "none" }
        await Self.waitForJugs(in: root)
        root.cacheDisplay(in: root.bounds, to: cached)
        let jugs = await Self.drawJugs(of: root, into: cached)
        try? cached.representation(using: .png, properties: [:])?.write(to: png)
        return jugs > 0 ? "cacheDisplay+jug" : "cacheDisplay"
    }

    // MARK: The menu-bar jug

    /// The menu-bar jug at its nine levels, six times its size, tinted as the menu bar tints a
    /// template image: dark on a light bar, light on a dark one (`menu-bar-jug.png`). The real
    /// menu bar cannot be captured without screen recording.
    private func writeMenuBarJug() {
        let scale: CGFloat = 6, glyph = CGSize(width: 19, height: 17), pad: CGFloat = 5
        let cell = CGSize(width: glyph.width + 2 * pad, height: glyph.height + 2 * pad)
        let size = CGSize(width: cell.width * 9, height: cell.height * 2)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let bars: [(ground: NSColor, ink: NSColor)] = [(NSColor(white: 0.93, alpha: 1), .black), (NSColor(white: 0.15, alpha: 1), .white)]
        for (row, bar) in bars.enumerated() {
            let band = CGRect(x: 0, y: CGFloat(1 - row) * cell.height, width: size.width, height: cell.height)
            bar.ground.setFill()
            band.fill()
            for level in 0...8 {
                let image = MenuBarJug.image(fill: Double(level) / 8)
                let tinted = NSImage(size: image.size, flipped: false) { rect in
                    image.draw(in: rect)
                    bar.ink.set()
                    rect.fill(using: .sourceAtop)
                    return true
                }
                tinted.draw(in: CGRect(x: CGFloat(level) * cell.width + pad, y: band.minY + pad, width: glyph.width, height: glyph.height))
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("menu-bar-jug.png"))
    }

    // MARK: The live jug

    /// The live jug is drawn into a Metal layer, which a window's own rendering leaves out: the
    /// capture would show an empty slot where it stands. Its picture is asked from the jug's own
    /// renderer (`MacJugCanvasView.picture`) and laid over the capture where the layer is. So in a
    /// `cacheDisplay+jug` capture the jug is the app's own drawing, but its place over the screen
    /// is the probe's: only a WindowServer capture shows what the screen composites.
    private static func drawJugs(of root: NSView, into bitmap: NSBitmapImageRep) async -> Int {
        guard #available(macOS 15, *), let context = NSGraphicsContext(bitmapImageRep: bitmap)?.cgContext else { return 0 }
        // The bitmap is in pixels; the views are in points.
        context.scaleBy(x: CGFloat(bitmap.pixelsWide) / max(root.bounds.width, 1) / max(context.ctm.a, 0.01),
                        y: CGFloat(bitmap.pixelsHigh) / max(root.bounds.height, 1) / max(context.ctm.d, 0.01))
        func placed(_ rect: CGRect) -> CGRect {
            root.isFlipped ? CGRect(x: rect.minX, y: root.bounds.height - rect.maxY, width: rect.width, height: rect.height) : rect
        }
        var drawn = 0
        // A jug whose screen says it cannot be seen (Today's, under the day-done scene) is left out.
        for jug in jugs(in: root) where !jug.isHiddenOrHasHiddenAncestor && jug.rest != .hidden {
            guard let live = await jug.picture(), let picture = matched(live, to: context.colorSpace) else { continue }
            context.saveGState()
            context.clip(to: placed(jug.convert(jug.visibleRect, to: root)))
            context.draw(picture, in: placed(jug.convert(jug.bounds, to: root)))
            context.restoreGState()
            drawn += 1
        }
        return drawn
    }

    /// The jug's picture holds colour multiplied by alpha in linear light and then given the sRGB
    /// curve, in Display P3, and the layer lays those numbers over the ground as they are. Core
    /// Graphics would first divide them by alpha to change the colour space, which whitens the
    /// see-through glass. So the picture is handed over in the capture's own space: as it is where
    /// that is a wide one like the layer's, and with its colours moved to sRGB by hand otherwise.
    private static func matched(_ picture: CGImage, to space: CGColorSpace?) -> CGImage? {
        guard let space else { return picture }
        if space.isWideGamutRGB { return picture.copy(colorSpace: space) }
        guard let data = picture.dataProvider?.data as Data? else { return nil }
        var bytes = [UInt8](data)
        let decoded = (0..<256).map { byte -> Double in
            let value = Double(byte) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        func coded(_ value: Double) -> UInt8 {
            let value = min(max(value, 0), 1)
            return UInt8((min(value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055, 1) * 255).rounded())
        }
        // Blue, green, red, alpha. Linear Display P3 to linear sRGB.
        for at in stride(from: 0, to: bytes.count - 3, by: 4) where bytes[at + 3] > 0 {
            let blue = decoded[Int(bytes[at])], green = decoded[Int(bytes[at + 1])], red = decoded[Int(bytes[at + 2])]
            bytes[at + 2] = coded(1.2249401 * red - 0.2249404 * green)
            bytes[at + 1] = coded(-0.0420569 * red + 1.0420571 * green)
            bytes[at] = coded(-0.0196376 * red - 0.0786361 * green + 1.0982735 * blue)
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: picture.width, height: picture.height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: picture.bytesPerRow, space: space, bitmapInfo: picture.bitmapInfo, provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    @available(macOS 15, *)
    private static func jugs(in root: NSView) -> [MacJugCanvasView] {
        ((root as? MacJugCanvasView).map { [$0] } ?? []) + root.subviews.flatMap(jugs(in:))
    }

    /// Up to three seconds for every jug on the screen to have drawn its first frames: the model
    /// loads off the main thread, and until then the still picture stands in its place.
    private static func waitForJugs(in root: NSView) async {
        guard #available(macOS 15, *) else { return }
        for _ in 0..<60 {
            let waiting = jugs(in: root).filter { !$0.isHiddenOrHasHiddenAncestor && $0.rest != .cannotDraw && $0.rest != .hidden }
            if waiting.allSatisfy({ $0.drawn >= 3 }) { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        // The still picture fades away over the live jug in 0.18 s.
        try? await Task.sleep(for: .milliseconds(260))
    }

    private func finish(failure: String?) {
        if let failure {
            try? Data((failure + "\n").utf8).write(to: directory.appendingPathComponent("\(name)-FAILED.txt"))
        }
        UserDefaults(suiteName: Self.defaultsSuite)?.removePersistentDomain(forName: Self.defaultsSuite)
        NSApp.terminate(nil)
    }

    /// The popup's throw out of the menu-bar item (or its tuck back in), about every 8 ms,
    /// read from what is on screen: the content's scale and opacity, and its frame in the
    /// window, whose top edge must stay put under the menu-bar item.
    static func motion(_ panel: PopupPanel, seconds: Double) async -> [[String: Double]] {
        let start = Date()
        var samples: [[String: Double]] = []
        while Date().timeIntervalSince(start) < seconds {
            var sample = ["t": Date().timeIntervalSince(start), "alpha": Double(panel.alphaValue)]
            if let layer = panel.contentView?.layer?.presentation() {
                sample["scale"] = (layer.value(forKeyPath: "transform.scale.x") as? Double) ?? 1
                sample["opacity"] = Double(layer.opacity)
                sample["minX"] = layer.frame.minX; sample["minY"] = layer.frame.minY
                sample["maxX"] = layer.frame.maxX; sample["maxY"] = layer.frame.maxY
            }
            samples.append(sample)
            try? await Task.sleep(for: .milliseconds(8))
        }
        return samples
    }

    /// Window and slab frames about every 8 ms while a section change settles.
    static func trace(_ panel: PopupPanel, seconds: Double) async -> [[String: Double]] {
        let start = Date()
        var samples: [[String: Double]] = []
        while Date().timeIntervalSince(start) < seconds {
            var sample = ["t": Date().timeIntervalSince(start), "windowHeight": panel.frame.height, "windowTop": panel.frame.maxY]
            if let slab = panel.slabFrame { sample["sheetHeight"] = slab.height; sample["sheetTop"] = slab.maxY }
            samples.append(sample)
            try? await Task.sleep(for: .milliseconds(8))
        }
        return samples
    }

    // MARK: Screen capture

    /// Runs /usr/sbin/screencapture; it may record the screen only when the terminal that
    /// launched the probe may (Privacy & Security > Screen Recording).
    private static func screencapture(_ arguments: [String]) -> Process? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x"] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        return process
    }

    private static func wait(for process: Process) async {
        while process.isRunning { try? await Task.sleep(for: .milliseconds(20)) }
    }

    /// The WindowServer's composite of the popup window alone, without its desktop.
    private func captureWindow(_ panel: NSWindow, to url: URL) async -> NSBitmapImageRep? {
        try? FileManager.default.removeItem(at: url)
        guard let process = Self.screencapture(["-o", "-l\(panel.windowNumber)", url.path]) else { return nil }
        await Self.wait(for: process)
        guard process.terminationStatus == 0, let data = try? Data(contentsOf: url),
              let bitmap = NSBitmapImageRep(data: data), bitmap.pixelsWide > 0 else { return nil }
        return bitmap
    }

    /// A video of the popup being thrown out of its menu-bar item and tucked back in: the
    /// status item and 420 pt of the screen under it. Needs screen recording.
    private func recordOpening(_ popup: PopupController) async {
        guard let item = popup.statusButton?.window?.frame else { return }
        let region = CGRect(x: item.minX - 40, y: item.maxY - 440, width: Theme.Size.panelWidth + 80, height: 440)
        guard let video = recordScreen(region, to: "\(name)-opening") else { return }
        try? await Task.sleep(for: .milliseconds(700))
        popup.statusButton?.performClick(nil)
        try? await Task.sleep(for: .milliseconds(650))
        popup.panel.cancelOperation(nil)
        await Self.wait(for: video)
        try? await Task.sleep(for: .milliseconds(300))
    }

    /// A two-second video of the tab bar at the slab's foot (4 pt around it) while a section
    /// changes. Only that part of the screen is recorded.
    private func recordTabBar(_ panel: PopupPanel, to label: String) -> Process? {
        guard let slab = panel.slabFrame else { return nil }
        let bar = CGRect(x: panel.frame.minX + slab.minX, y: panel.frame.minY + slab.minY,
                         width: slab.width, height: Theme.Size.tabBarHeight)
        return recordScreen(bar.insetBy(dx: -4, dy: -4), to: label)
    }

    /// A two-second video of the band of the slab above the tab bar (its full width, 230 pt
    /// up from it) while the Extras row's add field drops down.
    private func recordExtrasRow(_ panel: PopupPanel, to label: String) -> Process? {
        guard let slab = panel.slabFrame else { return nil }
        let band = CGRect(x: panel.frame.minX + slab.minX, y: panel.frame.minY + slab.minY + Theme.Size.tabBarHeight,
                          width: slab.width, height: 230)
        return recordScreen(band, to: label)
    }

    private func recordScreen(_ region: CGRect, to label: String) -> Process? {
        guard let primary = NSScreen.screens.first else { return nil }
        // screencapture -R takes top-left global coordinates.
        let top = primary.frame.maxY - region.maxY
        let url = directory.appendingPathComponent("\(label).mov")
        try? FileManager.default.removeItem(at: url)
        return Self.screencapture(["-v", "-V2", "-R\(Int(region.minX)),\(Int(top)),\(Int(region.width)),\(Int(region.height))", url.path])
    }

    // MARK: Report

    private func record(_ popup: PopupController, as label: String, trace: [[String: Double]]? = nil,
                        opening: [[String: Double]]? = nil) async {
        let panel = popup.panel
        guard let root = panel.contentView else { return }
        root.layoutSubtreeIfNeeded()
        let png = directory.appendingPathComponent("\(label).png")
        let capture: String
        let bitmap: NSBitmapImageRep
        if let window = await captureWindow(panel, to: png) {
            capture = "window-server"
            bitmap = window
        } else {
            // The slab is solid, so the window's own rendering shows it as it is.
            guard let cached = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { return }
            await Self.waitForJugs(in: root)
            root.cacheDisplay(in: root.bounds, to: cached)
            let jugs = await Self.drawJugs(of: root, into: cached)
            try? cached.representation(using: .png, properties: [:])?.write(to: png)
            capture = jugs > 0 ? "cacheDisplay+jug" : "cacheDisplay"
            bitmap = cached
        }
        let screen = panel.screen ?? NSScreen.main
        var report: [String: Any] = [
            "macOS": ProcessInfo.processInfo.operatingSystemVersionString,
            "screen": screen.map { Self.rect($0.frame) } ?? [],
            "visibleFrame": screen.map { Self.rect($0.visibleFrame) } ?? [],
            "statusItem": popup.statusButton?.window.map { Self.rect($0.frame) } ?? [],
            "windowClass": NSStringFromClass(type(of: panel)),
            "capture": capture,
            "frame": Self.rect(panel.frame),
            "isOpaque": panel.isOpaque,
            "clearBackground": panel.backgroundColor == .clear,
            "windowShadow": panel.hasShadow,
            "isKey": panel.isKeyWindow,
            "sheet": panel.slabFrame.map(Self.rect) ?? [],
            "foreignMaterials": panel.foreignMaterials,
            "pixels": Self.coverage(bitmap, size: root.bounds.size),
        ]
        if let trace { report["trace"] = trace }
        if let opening { report["opening"] = opening; report["layer"] = panel.layerGeometry }
        if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: directory.appendingPathComponent("\(label).json"))
        }
    }

    /// In points: the bounding box of pixels with any alpha, and the alpha at the window's corners.
    static func coverage(_ bitmap: NSBitmapImageRep, size: CGSize) -> [String: Any] {
        let width = bitmap.pixelsWide, height = bitmap.pixelsHigh
        let scale = size.width > 0 ? CGFloat(width) / size.width : 1
        func alpha(_ x: Int, _ y: Int) -> Double { Double(bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) }
        var minX = width, maxX = -1, minY = height, maxY = -1
        for y in stride(from: 0, to: height, by: 2) {
            for x in stride(from: 0, to: width, by: 2) where alpha(x, y) > 0.02 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        func points(_ value: Int) -> Double { Double(CGFloat(value) / scale) }
        return [
            "sizePoints": [Double(size.width), Double(size.height)],
            "coveredBox": [points(minX), points(minY), points(maxX + 1), points(maxY + 1)],
            "cornerAlpha": [alpha(0, 0), alpha(width - 1, 0), alpha(0, height - 1), alpha(width - 1, height - 1)],
        ]
    }

    static func rect(_ rect: CGRect) -> [Double] { [rect.minX, rect.minY, rect.width, rect.height].map(Double.init) }
}
