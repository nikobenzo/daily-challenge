import AppKit
import ChallengeCore
import ChallengeSyncKit
import Observation
import SwiftUI

/// The menu-bar item and the popup it opens: the app's own status item toggling a
/// borderless, non-activating, transparent panel that hosts TrackerPopup.
///
/// SwiftUI's MenuBarExtra(.window) is not used: on macOS 27 the system presents it through
/// a scene session that sizes the window from the root's minimum size, fills it with its own
/// backdrop and never animates or shrinks it, so the 420 pt slab could not be shown as
/// designed (docs/design-system.md#menu-bar-icon-and-popup).
@MainActor
final class PopupController: NSObject {
    let panel: PopupPanel
    private let statusItem: NSStatusItem
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []

    init(content: some View) {
        panel = PopupPanel(content: content)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(toggle)
            // Menu-bar items respond on press, like the system's own.
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        }
        panel.dismiss = { [weak self] in self?.close() }
        updateGlyph()
    }

    /// Open from the click until close() starts the fade-out.
    private(set) var isOpen = false
    /// Runs each time the popup opens (the welcome window ticks its first step).
    var onOpen: (() -> Void)?
    /// Runs each time the popup opens: water alerts already delivered are out of date.
    var acknowledge: (() -> Void)?
    var statusButton: NSStatusBarButton? { statusItem.button }

    @objc func toggle() {
        if isOpen { close() } else { open() }
    }

    func open() {
        guard !isOpen, let button = statusItem.button else { return }
        isOpen = true
        panel.present(below: anchor(for: button), reduceMotion: reduceMotion)
        // Clicks in other apps, another app activating or a Space change close the popup;
        // clicks in our own popovers and the status item do not.
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated {
                // macOS 27 delivers status-item clicks through the system menu bar: a click on
                // our own item reaches this monitor too, and toggle() already handles it.
                guard let self, !Self.statusItemCopies().contains(where: { $0.frame.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation) }) else { return }
                self.close()
            }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown], handler: { [weak self] event in
            let windowNumber = event.windowNumber, location = event.locationInWindow
            let outside = MainActor.assumeIsolated {
                guard let self, windowNumber == self.panel.windowNumber, !self.panel.isOnSlab(location) else { return false }
                self.close()
                return true
            }
            return outside ? nil : event
        }) { monitors.append(local) }
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            MainActor.assumeIsolated { self?.close() }
        })
        observers.append(workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        })
        updateGlyph()
        acknowledge?()
        onOpen?()
    }

    func close() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
        guard isOpen else { return }
        isOpen = false
        panel.dismissAnimated(reduceMotion: reduceMotion)
        updateGlyph()
    }

    /// Fixture-only: nil follows the system's Reduce Motion setting.
    var reduceMotionOverride: Bool?
    private var reduceMotion: Bool { reduceMotionOverride ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// How full the menu-bar jug is drawn: the day's water as a share of its goal, 0...1.
    var fill: Double = 0 {
        didSet { if abs(fill - oldValue) > 0.001 { updateGlyph() } }
    }

    /// The jug, filled to the day's water, highlighted while the popup is open.
    private func updateGlyph() {
        guard let button = statusItem.button else { return }
        button.image = MenuBarJug.image(fill: fill)
        button.setAccessibilityLabel("Daily Challenge")
        button.highlight(isOpen)
    }

    /// The status item's frame on screen. With a menu bar on every display the item is
    /// drawn once per display; open under the copy that was clicked.
    private func anchor(for button: NSStatusBarButton) -> CGRect {
        let mouse = NSEvent.mouseLocation
        if let clicked = Self.statusItemCopies().first(where: { $0.frame.insetBy(dx: -2, dy: -2).contains(mouse) }) { return clicked.frame }
        return button.window?.frame ?? CGRect(x: mouse.x, y: mouse.y, width: 0, height: 0)
    }

    /// The windows drawing our status item (the app has no other status items).
    private static func statusItemCopies() -> [NSWindow] {
        NSApp.windows.filter { NSStringFromClass(type(of: $0)) == "NSStatusBarWindow" && $0.isVisible }
    }
}

/// The popup window: transparent outside the slab, no window shadow (the slab draws its own,
/// which follows its animated height). The window starts at the menu bar, the slab 8 pt
/// below it, so the shadow above the slab is not cut off at the window's edge. Its height
/// follows AnimatedPopupStack through PopupWindowAdapter.
final class PopupPanel: NSPanel {
    /// Transparent room around the 420 pt slab for its shadow (sides and bottom).
    static let margin = Theme.Size.shadowMargin
    /// Transparent room above the slab: the gap under the menu bar.
    static let topMargin = Theme.Size.menuBarGap
    static let width = Theme.Size.panelWidth + 2 * margin

    var dismiss: (() -> Void)?
    /// The slab's height, lip included, or nil before the first layout.
    private(set) var contentHeight: CGFloat?
    /// The status item's frame, once presented.
    private var anchor: CGRect?
    /// How tall the slab may be on the screen it opens on; the content reads it.
    let room = PopupRoom()
    /// Room kept between the slab's lip and the bottom of the screen's usable area.
    static let bottomInset: CGFloat = 8

    init(content: some View) {
        super.init(contentRect: CGRect(x: 0, y: 0, width: Self.width, height: 400),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .popUpMenu
        isFloatingPanel = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingView(rootView: content
            .padding(EdgeInsets(top: Self.topMargin, leading: Self.margin, bottom: Self.margin, trailing: Self.margin))
            .environment(room))
        // The panel sets its own frame; the hosting view never constrains it.
        host.sizingOptions = []
        contentView = host
        // Lay out once so the first open already knows its height.
        host.layoutSubtreeIfNeeded()
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { dismiss?() }

    func present(below anchor: CGRect, reduceMotion: Bool = false) {
        self.anchor = anchor
        closing += 1
        contentView?.layer?.removeAllAnimations()
        alphaValue = 1
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        room.slabLimit = screen.map { Self.slabLimit(anchor: anchor, visibleFrame: $0.visibleFrame) }
        contentView?.layoutSubtreeIfNeeded()
        if let contentHeight { setFrame(frame(for: contentHeight), display: false) }
        orderFrontRegardless()
        makeKey()
        throwOut(reduceMotion: reduceMotion)
    }

    /// Counts presentations, so a close that was overtaken by a new open never hides it.
    private var closing = 0

    func dismissAnimated(reduceMotion: Bool = false) {
        closing += 1
        let token = closing
        let finish: @MainActor () -> Void = { [weak self] in
            guard let self, self.closing == token else { return }
            self.orderOut(nil)
            self.contentView?.layer?.removeAllAnimations()
            self.alphaValue = 1
        }
        guard !reduceMotion, let layer = contentView?.layer else {
            // Reduce Motion: the end state, after one short fade.
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.12
                animator().alphaValue = 0
            }, completionHandler: { MainActor.assumeIsolated(finish) })
            return
        }
        // Tucked back into the menu-bar item: ease-in, 0.2 s, to 0.41 of its size.
        let tuck = CAAnimationGroup()
        tuck.animations = [Self.animation("transform", from: CATransform3DIdentity, to: origin(scale: 0.41)),
                           Self.animation("opacity", from: 1, to: 0)]
        tuck.duration = 0.2
        tuck.timingFunction = CAMediaTimingFunction(name: .easeIn)
        tuck.fillMode = .forwards
        tuck.isRemovedOnCompletion = false
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated(finish) }
        layer.add(tuck, forKey: "tuck")
        CATransaction.commit()
    }

    /// Thrown out of the menu-bar item: the direction's throw curve, no overshoot.
    private func throwOut(reduceMotion: Bool) {
        guard !reduceMotion, let layer = contentView?.layer else { return }
        let fly = CAAnimationGroup()
        let fade = Self.animation("opacity", from: 0, to: 1)
        fade.duration = 0.08
        fly.animations = [Self.animation("transform", from: origin(scale: 0.41), to: CATransform3DIdentity), fade]
        fly.duration = 0.25
        fly.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
        layer.add(fly, forKey: "throw")
    }

    private static func animation(_ keyPath: String, from: Any, to: Any) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = from
        animation.toValue = to
        return animation
    }

    /// The slab scaled about the menu-bar item's foot: the top of the window, under the item.
    private func origin(scale: CGFloat) -> CATransform3D {
        guard let layer = contentView?.layer else { return CATransform3DIdentity }
        let bounds = layer.bounds
        let x = min(max((anchor?.midX ?? frame.midX) - frame.minX, Self.margin), frame.width - Self.margin)
        // A layer's transform turns about its anchor point, in its superlayer's axes: find
        // the window's top edge from there, whichever way those axes run.
        let top: CGFloat = layer.superlayer?.contentsAreFlipped() == true ? 0 : bounds.height
        let pivot = CGPoint(x: x - layer.anchorPoint.x * bounds.width, y: top - layer.anchorPoint.y * bounds.height)
        var transform = CATransform3DMakeTranslation(pivot.x, pivot.y, 0)
        transform = CATransform3DScale(transform, scale, scale, 1)
        return CATransform3DTranslate(transform, -pivot.x, -pivot.y, 0)
    }

    /// For the developer probe: which way the content layer's superlayer runs, and its anchor.
    var layerGeometry: [String: Double] {
        guard let layer = contentView?.layer else { return [:] }
        return ["superlayerFlipped": layer.superlayer?.contentsAreFlipped() == true ? 1 : 0,
                "anchorX": layer.anchorPoint.x, "anchorY": layer.anchorPoint.y,
                "positionX": layer.position.x, "positionY": layer.position.y]
    }

    /// Fits the window to the popup's content, keeping the top edge where it is.
    func fit(contentHeight height: CGFloat) {
        guard height > 0 else { return }
        contentHeight = height
        let target = frame(for: height)
        guard abs(target.height - frame.height) > 0.5 || abs(target.minX - frame.minX) > 0.5 || abs(target.maxY - frame.maxY) > 0.5 else { return }
        setFrame(target, display: isVisible)
    }

    /// Under the status item: the slab's left edge at the item's, kept 8 pt inside the
    /// screen; the window's top at the menu bar, the slab Theme.Size.menuBarGap below.
    func frame(for contentHeight: CGFloat) -> CGRect {
        let height = contentHeight + Self.topMargin + Self.margin
        guard let anchor else { return CGRect(x: frame.minX, y: frame.maxY - height, width: Self.width, height: height) }
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        return Self.frame(contentHeight: contentHeight, anchor: anchor, visibleFrame: screen?.visibleFrame ?? anchor)
    }

    /// The tallest slab (lip included) that still ends above the bottom of the screen's usable
    /// area, where the Dock may be: a section taller than this scrolls inside the slab, so the
    /// tab bar is never pushed off the screen. Never less than 320 pt.
    static func slabLimit(anchor: CGRect, visibleFrame: CGRect) -> CGFloat {
        let top = min(anchor.minY, visibleFrame.maxY)
        return max(320, top - topMargin - visibleFrame.minY - bottomInset)
    }

    static func frame(contentHeight: CGFloat, anchor: CGRect, visibleFrame: CGRect) -> CGRect {
        let inset: CGFloat = 8
        let sheetX = min(max(anchor.minX, visibleFrame.minX + inset), visibleFrame.maxX - inset - Theme.Size.panelWidth)
        let top = min(anchor.minY, visibleFrame.maxY)
        let height = contentHeight + topMargin + margin
        return CGRect(x: sheetX - margin, y: top - height, width: width, height: height)
    }

    /// Whether a point (window coordinates) is on the slab or its lip, rather than in the
    /// transparent shadow margin around it.
    func isOnSlab(_ point: CGPoint) -> Bool {
        let content = contentHeight ?? (frame.height - Self.topMargin - Self.margin)
        let slab = CGRect(x: Self.margin, y: frame.height - Self.topMargin - content, width: Theme.Size.panelWidth, height: content)
        return slab.contains(point)
    }
}

extension PopupPanel {
    /// The slab's own frame (its face, without the lip), in window coordinates.
    var slabFrame: CGRect? {
        var found: CGRect?
        func walk(_ view: NSView) {
            if found == nil, view is SlabMarkerView { found = view.convert(view.bounds, to: nil) }
            view.subviews.forEach(walk)
        }
        if let root = contentView { walk(root) }
        return found
    }

    /// Any system material in the window: the slab is solid, so there must be none
    /// (MenuBarExtra's backdrop was one).
    var foreignMaterials: [String] {
        var found: [String] = []
        func walk(_ view: NSView) {
            if view is NSVisualEffectView { found.append(NSStringFromClass(type(of: view))) }
            for sublayer in view.layer?.sublayers ?? [] where NSStringFromClass(type(of: sublayer)).contains("Backdrop") {
                found.append(NSStringFromClass(type(of: sublayer)))
            }
            view.subviews.forEach(walk)
        }
        if let root = contentView { walk(root) }
        return found
    }
}

/// What the popup's content needs to know about the screen it is on.
@MainActor @Observable
final class PopupRoom {
    /// The tallest the slab may be, lip included; nil outside the real popup (tests, renders).
    var slabLimit: CGFloat?
}

/// Reports the slab's height to the PopupPanel hosting it, after SwiftUI's own update pass.
/// Test hosts and fixture renders keep their own size.
struct PopupWindowAdapter: NSViewRepresentable {
    /// The slab's full height, lip included, or nil before layout.
    let height: CGFloat?

    func makeNSView(context: Context) -> AdapterView { AdapterView() }

    func updateNSView(_ view: AdapterView, context: Context) {
        view.desiredHeight = height
        view.scheduleFit()
    }

    final class AdapterView: NSView {
        var desiredHeight: CGFloat?
        private var pendingFit = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            scheduleFit()
        }

        /// Never resize during SwiftUI's own update pass.
        func scheduleFit() {
            guard !pendingFit else { return }
            pendingFit = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                pendingFit = false
                guard let panel = window as? PopupPanel, let height = desiredHeight else { return }
                panel.fit(contentHeight: height)
            }
        }
    }
}

/// The slab under the menu bar: a section on top, the tab bar at its foot. The section's
/// height follows its content with the direction's throw, and the popup window stays at
/// least as tall as the moving slab so nothing is cut: growing enlarges the (transparent)
/// window first, shrinking releases it after the move. The foot keeps its own height and
/// rides the slab's bottom edge. The slab casts the one soft shadow, which moves with it.
///
/// A section taller than the screen has room for (`PopupRoom.slabLimit`: a long Today on a small
/// display) is held at that height and scrolls inside the slab, so the foot stays on screen.
struct AnimatedPopupStack<Sheet: View, Foot: View>: View {
    @ViewBuilder var sheet: () -> Sheet
    @ViewBuilder var foot: () -> Foot
    @Environment(\.trackerReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(PopupRoom.self) private var room: PopupRoom?
    /// The section's own height, however much of it fits.
    @State private var natural: CGFloat?
    @State private var displayed: CGFloat?
    @State private var footHeight: CGFloat = 0
    @State private var held: CGFloat?
    @State private var settle: Task<Void, Never>?

    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    /// What the window holds besides the section: the foot and the slab's lip.
    private var chrome: CGFloat { footHeight + Theme.Size.slabLip }
    /// The tallest the section may be shown, or nil where nothing limits it.
    private var cap: CGFloat? { room?.slabLimit.map { max(200, $0 - chrome) } }
    private var scrolls: Bool {
        guard let cap, let natural else { return false }
        return natural > cap + 0.5
    }

    var body: some View {
        VStack(spacing: 0) {
            // Always a scroll view, so a section keeps its state when it starts to need one.
            ScrollView(.vertical) {
                sheet()
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        natural = height
                        update(to: min(height, cap ?? height))
                    }
            }
            .scrollDisabled(!scrolls)
            .scrollIndicators(scrolls ? .automatic : .never)
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: displayed, alignment: .top)
            .clipped()
            .onChange(of: cap) { _, cap in
                if let natural { update(to: min(natural, cap ?? natural)) }
            }
            foot()
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    held = held.map { $0 - footHeight + height }
                    footHeight = height
                }
        }
        .slab()
        .background {
            OuterShadow(cornerRadius: Theme.Size.sheetRadius, color: Theme.slabShadow,
                        blur: Theme.Size.sheetShadowBlur, y: Theme.Size.sheetShadowY + Theme.Size.slabLip)
        }
        .frame(width: Theme.Size.panelWidth)
        .frame(height: held, alignment: .top)
        // Controls draw the design's own focus line (focusHalo) instead.
        .focusEffectDisabled()
        .background(PopupWindowAdapter(height: held))
    }

    private func update(to natural: CGFloat) {
        guard let current = displayed else {
            displayed = natural
            held = natural + chrome
            return
        }
        guard abs(natural - current) > 0.5 else { return }
        settle?.cancel()
        let total = natural + chrome
        if natural > current { held = total } else { held = max(held ?? 0, current + chrome) }
        withAnimation(reduceMotion ? Theme.Motion.reducedResize : Theme.Motion.sectionResize) { displayed = natural }
        guard natural < current else { return }
        settle = Task { @MainActor in
            try? await Task.sleep(for: Theme.Motion.resizeHold)
            guard !Task.isCancelled else { return }
            held = total
        }
    }
}

// MARK: The menu-bar jug

/// Keeps the menu-bar jug as full as the day's water, and empties it at midnight.
@MainActor
final class MenuBarWater {
    private let tracker: TrackerModel
    private let auth: ProofModel
    private weak var popup: PopupController?
    private var midnight: Task<Void, Never>?

    init(tracker: TrackerModel, auth: ProofModel, popup: PopupController) {
        self.tracker = tracker; self.auth = auth; self.popup = popup
        update()
        midnight = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let dates = self?.tracker.dates else { return }
                let now = Date()
                let next = dates.calendar.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(3_600)
                do { try await Task.sleep(for: .seconds(max(1, next.timeIntervalSince(now) + 1))) } catch { return }
                // A new day starts empty, whether or not the popup is opened.
                if self?.tracker.dayHasChanged == true { self?.tracker.refresh() }
            }
        }
    }

    deinit { midnight?.cancel() }

    private func update() {
        let fill = withObservationTracking {
            Self.fill(challenge: auth.ownerID == tracker.ownerID ? tracker.challenge : nil, now: tracker.now)
        } onChange: { [weak self] in
            Task { @MainActor in self?.update() }
        }
        popup?.fill = fill
    }

    /// Today's water as a share of the day's goal, 0...1; empty when signed out or not started.
    static func fill(challenge: Challenge?, now: Date) -> Double {
        guard let challenge else { return 0 }
        let summary = challenge.summary(on: now, asOf: now)
        guard summary.status == .inProgress || summary.status == .complete else { return 0 }
        return min(1, Double(summary.waterMillilitres) / Double(max(1, summary.targets.water.goal)))
    }
}


/// The menu-bar glyph: the jug's outline, filled from the bottom to the day's water. A
/// template image, so the menu bar tints it for Light, Dark and the highlighted state.
@MainActor
enum MenuBarJug {
    private static var cache: [Int: NSImage] = [:]

    static func image(fill: Double) -> NSImage {
        // Nine levels are all the glyph can show at 18 pt.
        let level = Int((min(1, max(0, fill)) * 8).rounded())
        if let cached = cache[level] { return cached }
        let size = CGSize(width: 19, height: 17)
        // AppKit may run this handler on any thread, so it must not belong to the main actor:
        // in Swift 6 a main-actor closure called from another thread stops the app.
        let image = NSImage(size: size, flipped: true) { @Sendable _ in
            let body = Self.body(in: CGRect(x: 1.2, y: 1.2, width: 12.6, height: 14.6))
            if level > 0 {
                NSGraphicsContext.saveGraphicsState()
                body.addClip()
                let top = 15.8 - 11.4 * CGFloat(level) / 8
                NSColor.black.setFill()
                NSBezierPath(rect: CGRect(x: 0, y: top, width: size.width, height: size.height - top)).fill()
                NSGraphicsContext.restoreGraphicsState()
            }
            NSColor.black.setStroke()
            body.lineWidth = 1.5
            body.lineJoinStyle = .round
            body.stroke()
            let handle = NSBezierPath()
            handle.move(to: CGPoint(x: 13.3, y: 5.8))
            handle.curve(to: CGPoint(x: 13.5, y: 11.6), controlPoint1: CGPoint(x: 17.6, y: 5.2), controlPoint2: CGPoint(x: 17.8, y: 11.8))
            handle.lineWidth = 1.5
            handle.lineCapStyle = .round
            handle.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Daily Challenge"
        cache[level] = image
        return image
    }

    /// A short neck over a round belly, as the brand's jug stands.
    private nonisolated static func body(in rect: CGRect) -> NSBezierPath {
        let path = NSBezierPath()
        let neck = rect.width * 0.28, lip = rect.height * 0.16
        path.move(to: CGPoint(x: rect.midX - neck, y: rect.minY))
        path.line(to: CGPoint(x: rect.midX + neck, y: rect.minY))
        path.line(to: CGPoint(x: rect.midX + neck * 0.86, y: rect.minY + lip))
        path.curve(to: CGPoint(x: rect.midX, y: rect.maxY),
                   controlPoint1: CGPoint(x: rect.maxX + rect.width * 0.14, y: rect.minY + rect.height * 0.42),
                   controlPoint2: CGPoint(x: rect.maxX - rect.width * 0.04, y: rect.maxY))
        path.curve(to: CGPoint(x: rect.midX - neck * 0.86, y: rect.minY + lip),
                   controlPoint1: CGPoint(x: rect.minX + rect.width * 0.04, y: rect.maxY),
                   controlPoint2: CGPoint(x: rect.minX - rect.width * 0.14, y: rect.minY + rect.height * 0.42))
        path.close()
        return path
    }
}
