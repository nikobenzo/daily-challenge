import Metal
import OSLog
import QuartzCore
import RealityKit
import SwiftUI
import UIKit

/// The picture of the live jug. It is drawn with RealityKit's `RealityRenderer` into a Metal layer,
/// and only when there is something new to show: a display link runs while the jug moves (60 frames
/// a second for a move or moving water, 30 for the idle loop), stops as soon as it stands still, and
/// does not run at all while the jug cannot be seen. `RealityView` draws every frame of the screen's
/// refresh for as long as it is in a window; it offers no pause and no frame rate.
struct JugCanvas: UIViewRepresentable {
    let stage: JugStage

    func makeUIView(context: Context) -> JugCanvasView { JugCanvasView(stage: stage) }

    func updateUIView(_ view: JugCanvasView, context: Context) {}

    static func dismantleUIView(_ view: JugCanvasView, coordinator: ()) { view.close() }
}

/// What can be taken away from the live jug to see that the still picture takes its place and
/// stays: by a test (`JugStage.injected`), or with `-jug-fault <name>` on a Debug fixture launch.
/// A release build takes nothing away.
enum JugFault: String, CaseIterable {
    /// The water's mesh cannot be made, though the model has loaded.
    case water
    /// The phone gives the layer no Metal device to draw with.
    case layer
    /// RealityKit's renderer cannot be made.
    case renderer
    /// The layer hands out no picture to draw into.
    case drawable
    /// Drawing a frame throws.
    case frame

    #if DEBUG
    @MainActor static let launched: JugFault? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard PhoneFixtures.isFixtureLaunch, let flag = arguments.firstIndex(of: "-jug-fault"),
              arguments.indices.contains(flag + 1) else { return nil }
        return JugFault(rawValue: arguments[flag + 1])
    }()
    #endif
}

final class JugCanvasView: UIView {
    /// Why the clock stands, or nil while it runs.
    enum Rest: String, Equatable {
        case notLoaded = "the model has not loaded"
        case noWindow = "the jug is in no window"
        case appNotActive = "the app is not active"
        case covered = "something is presented over the jug"
        case hidden = "the jug's screen is not showing, or it is scrolled out of view"
        case still = "nothing moves"
        case scrolling = "the screen is scrolling and the jug only idles"
        case cannotDraw = "the phone cannot draw the jug"
    }

    private let stage: JugStage
    private var renderer: RealityRenderer?
    private var link: CADisplayLink?
    private var last: CFTimeInterval?
    private var rate = 0
    private(set) var rest: Rest? = .notLoaded
    private var outputs: [(texture: ObjectIdentifier, output: RealityRenderer.CameraOutput)] = []
    private let presenter = Presenter()
    private var failed = false
    /// Frames in a row for which the layer had no picture to draw into.
    private var misses = 0
    /// How often the phone was asked for something to draw with: a renderer, a picture to draw into.
    /// A jug that could not be drawn asks for nothing more; the tests count on it.
    private(set) var asks = 0
    private var meter = Meter()
    private static let log = Logger(subsystem: "app.daily-challenge.ios", category: "jug")
    /// The layer waits up to a second for a picture to draw into before it says there is none. One
    /// such frame can be a hiccup; after the second in a row the jug stops asking.
    private static let missesAllowed = 2

    private enum Failure: Error {
        case nothingToDraw, noMetalDevice, noDrawable, asked(JugFault)
    }

    override class var layerClass: AnyClass { CAMetalLayer.self }
    private var metal: CAMetalLayer? { layer as? CAMetalLayer }

    init(stage: JugStage) {
        self.stage = stage
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        if let metal {
            metal.device = MTLCreateSystemDefaultDevice()
            // What RealityKit wrote for `RealityView` too: sRGB-coded bytes, shown as Display P3, with
            // the ground's colour already multiplied into see-through pixels.
            metal.pixelFormat = .bgra8Unorm_srgb
            metal.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
            metal.isOpaque = false
            metal.framebufferOnly = false
            metal.maximumDrawableCount = Presenter.capacity
        }
        let centre = NotificationCenter.default
        centre.addObserver(self, selector: #selector(sceneChanged), name: UIScene.didActivateNotification, object: nil)
        centre.addObserver(self, selector: #selector(sceneChanged), name: UIScene.willDeactivateNotification, object: nil)
        stage.wake = { [weak self] in self?.wake() }
        if meter.isOn { presenter.keepsCount() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    /// The clock runs: there is something to draw and the jug can be seen.
    var isRunning: Bool { link.map { !$0.isPaused } ?? false }

    /// The view is leaving for good, or the jug cannot be drawn: the clock and the renderer go.
    func close() {
        link?.invalidate()
        link = nil
        renderer?.entities.removeAll()
        renderer = nil
        outputs.removeAll()
    }

    // MARK: Seen or not

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let scale = window?.screen.scale { contentScaleFactor = scale }
        setNeedsLayout()
        wake()
    }

    /// A sheet, an alert or a menu over the jug dims what is behind it.
    override func tintColorDidChange() {
        super.tintColorDidChange()
        wake()
    }

    @objc private func sceneChanged() { wake() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let metal else { return }
        let size = CGSize(width: (bounds.width * contentScaleFactor).rounded(),
                          height: (bounds.height * contentScaleFactor).rounded())
        guard size != metal.drawableSize, size.width >= 1, size.height >= 1 else { return }
        metal.drawableSize = size
        outputs.removeAll()
        stage.redraw()
    }

    /// Why the jug is not to be drawn now, whatever it is doing.
    private var unseen: Rest? {
        if failed { return .cannotDraw }
        guard stage.phase == .ready else { return .notLoaded }
        guard let window else { return .noWindow }
        if let scene = window.windowScene, scene.activationState != .foregroundActive { return .appNotActive }
        if tintAdjustmentMode == .dimmed { return .covered }
        return stage.isVisible ? nil : .hidden
    }

    /// Why the clock stands now: the jug cannot be seen, or it only idles on a screen that is being
    /// scrolled. A jug that cannot be drawn is never taken for one that waits (`unseen` comes
    /// first), and a frame the layer had no picture for is asked for again whatever the screen does,
    /// so the second miss in a row is found as soon as without a scroll.
    private var waits: Rest? {
        if let unseen { return unseen }
        return misses == 0 && stage.waitsForScroll ? .scrolling : nil
    }

    /// Something changed: the jug was told something, or it may be seen again. Starts the clock if
    /// there is anything to draw.
    func wake() {
        if let waits {
            pause(waits)
            return
        }
        if link == nil {
            let beat = Beat()
            beat.view = self
            let link = CADisplayLink(target: beat, selector: #selector(Beat.tick))
            link.isPaused = true
            link.add(to: .main, forMode: .common)
            self.link = link
        }
        guard let link, link.isPaused else { return }
        if rest != nil {
            rest = nil
            if meter.isOn { Self.log.notice("jug meter: the clock runs") }
        }
        last = nil
        presenter.rested()
        setRate(stage.rate)
        link.isPaused = false
    }

    private func pause(_ why: Rest) {
        link?.isPaused = true
        last = nil
        guard why != rest else { return }
        rest = why
        if meter.isOn { Self.log.notice("jug meter: the clock stands, \(why.rawValue, privacy: .public)") }
    }

    private func setRate(_ wanted: Int) {
        guard wanted != rate, wanted > 0, let link else { return }
        rate = wanted
        let frames = Float(wanted)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: frames, maximum: frames, preferred: frames)
    }

    // MARK: Drawing

    fileprivate func tick(_ link: CADisplayLink) {
        if let waits {
            pause(waits)
            return
        }
        // Making the renderer and drawing its first frame each hold the main thread for some
        // hundredths of a second. They take a tick each, so a touch is answered in between.
        if renderer == nil, !failed {
            makeRenderer()
            return
        }
        let now = link.targetTimestamp
        let seconds = last.map { max(0, now - $0) } ?? 0
        last = now
        if !stage.hasDrawn { stage.presented(presenter.presented) }
        #if DEBUG
        // What is counted to see that an idling jug is not drawn while its screen scrolls: each
        // frame, and for one drawn during a scroll what the jug was busy with.
        let busy = PerfProbe.isCounting && stage.isScrolled ? stage.business : nil
        #endif
        let beat = stage.tick(seconds)
        if beat.draws {
            draw(seconds)
            #if DEBUG
            PerfProbe.note(busy.map { "jug.frameInScroll.\($0)" } ?? "jug.frame")
            #endif
        }
        // The jug could not be drawn: the clock has gone, and the still picture is back.
        if failed { return }
        if meter.isOn, let report = meter.count(drew: beat.draws, water: stage.waterWrites, at: now) {
            let shown = presenter.takeCount()
            Self.log.notice("""
                jug meter: \(report.ticks) ticks, \(report.frames) frames drawn and \(shown.frames) shown in the last \
                second, at most \(Int((shown.longestWait * 1000).rounded())) ms between two, the water written \
                again in \(report.water)
                """)
        }
        // A frame the layer had no picture for is still owed (`draw`): the clock goes on for it.
        if beat.rests, misses == 0 {
            pause(.still)
        } else {
            setRate(beat.rate)
        }
    }

    private func makeRenderer() {
        asks += 1
        do {
            guard let root = stage.root, let camera = stage.camera else { throw Failure.nothingToDraw }
            guard metal?.device != nil, stage.fault != .layer else { throw Failure.noMetalDevice }
            if stage.fault == .renderer { throw Failure.asked(.renderer) }
            let renderer = try RealityRenderer()
            renderer.entities.append(root)
            renderer.activeCamera = camera
            // Plain, sharp drawing in the app's own colours, on nothing: the screen shows through.
            renderer.cameraSettings.antialiasing = .multisample4X
            renderer.cameraSettings.colorBackground = .color(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0))
            self.renderer = renderer
        } catch {
            cannotDraw(error)
        }
    }

    private func draw(_ seconds: TimeInterval) {
        guard !failed, let renderer, let metal, metal.drawableSize.width >= 1 else { return }
        asks += 1
        do {
            guard let drawable = stage.fault == .drawable ? nil : metal.nextDrawable() else {
                misses += 1
                if misses >= Self.missesAllowed { throw Failure.noDrawable }
                // This frame is owed: asked for again at the next beat, and only then given up.
                stage.redraw()
                return
            }
            misses = 0
            let output = try output(for: drawable.texture)
            presenter.take(drawable)
            do {
                if stage.fault == .frame { throw Failure.asked(.frame) }
                try renderer.updateAndRender(deltaTime: seconds, cameraOutput: output, onComplete: presenter.present)
            } catch {
                presenter.giveBack()
                throw error
            }
        } catch {
            cannotDraw(error)
        }
    }

    /// Without a picture the still picture takes the jug's place, once and for good: the clock and
    /// the renderer go, nothing is asked of the phone again, and the stage lets the model go.
    private func cannotDraw(_ error: any Error) {
        guard !failed else { return }
        failed = true
        Self.log.error("The 3D jug could not be drawn: \(String(describing: error), privacy: .public)")
        close()
        stage.drawingFailed()
    }

    /// The layer hands out the same few textures again and again; what the renderer needs to draw
    /// into one is made once for each.
    private func output(for texture: any MTLTexture) throws -> RealityRenderer.CameraOutput {
        let identity = ObjectIdentifier(texture)
        if let known = outputs.first(where: { $0.texture == identity }) { return known.output }
        let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: texture))
        if outputs.count >= Presenter.capacity * 2 { outputs.removeAll(keepingCapacity: true) }
        outputs.append((identity, output))
        return output
    }

    /// The display link keeps its target; this keeps the link from keeping the view.
    @MainActor private final class Beat: NSObject {
        weak var view: JugCanvasView?

        @objc func tick(_ link: CADisplayLink) { view?.tick(link) }
    }

    /// Debug builds, `-jug-meter`: says in the log how many frames were drawn and shown each second,
    /// the longest wait between two of them, and when and why the clock stops. How "nothing is drawn
    /// while the jug is not seen" and "a pour is shown evenly" are checked.
    private struct Meter {
        #if DEBUG
        let isOn = ProcessInfo.processInfo.arguments.contains("-jug-meter")
        #else
        let isOn = false
        #endif
        private var since: CFTimeInterval?
        private var ticks = 0
        private var frames = 0
        private var written = 0

        /// `water` is the stage's running count of how often the water's vertices were written.
        mutating func count(drew: Bool, water: Int, at now: CFTimeInterval) -> (ticks: Int, frames: Int, water: Int)? {
            ticks += 1
            if drew { frames += 1 }
            guard let since else {
                self.since = now
                written = water
                return nil
            }
            guard now - since >= 1 else { return nil }
            defer {
                self.since = now
                ticks = 0
                frames = 0
                written = water
            }
            return (ticks, frames, water - written)
        }
    }
}

/// Shows each finished frame. The renderer says on a thread of its own when a frame is done; the
/// frames wait here in the order they were started, in room made once.
private final class Presenter: @unchecked Sendable {
    static let capacity = 3

    private let lock = NSLock()
    private var waiting = [(any CAMetalDrawable)?](repeating: nil, count: capacity)
    private var first = 0
    private var count = 0
    private var shown = 0
    /// For the meter only: the frames shown since it last asked, when the last one was shown, and the
    /// longest wait between two.
    private var counts = false
    private var counted = 0
    private var lastShown: CFTimeInterval = 0
    private var longestWait: CFTimeInterval = 0
    /// Made once, so no frame makes a closure of its own.
    private(set) var present: @Sendable (RealityRenderer) -> Void = { _ in }

    init() {
        present = { [weak self] _ in self?.showNext() }
    }

    /// Frames shown so far.
    var presented: Int {
        lock.lock()
        defer { lock.unlock() }
        return shown
    }

    func keepsCount() {
        lock.lock()
        defer { lock.unlock() }
        counts = true
    }

    /// The clock stood: the time since the last frame is no wait between two.
    func rested() {
        lock.lock()
        defer { lock.unlock() }
        lastShown = 0
    }

    func takeCount() -> (frames: Int, longestWait: CFTimeInterval) {
        lock.lock()
        defer {
            counted = 0
            longestWait = 0
            lock.unlock()
        }
        return (counted, longestWait)
    }

    func take(_ drawable: any CAMetalDrawable) {
        lock.lock()
        defer { lock.unlock() }
        if count == Self.capacity {
            // Cannot happen while the layer has `capacity` textures; the oldest is let go unshown.
            waiting[first] = nil
            first = (first + 1) % Self.capacity
            count -= 1
        }
        waiting[(first + count) % Self.capacity] = drawable
        count += 1
    }

    /// The frame taken last was not drawn after all.
    func giveBack() {
        lock.lock()
        defer { lock.unlock() }
        guard count > 0 else { return }
        count -= 1
        waiting[(first + count) % Self.capacity] = nil
    }

    private func showNext() {
        lock.lock()
        let drawable = count > 0 ? waiting[first] : nil
        if count > 0 {
            waiting[first] = nil
            first = (first + 1) % Self.capacity
            count -= 1
            shown += 1
            if counts {
                let now = CACurrentMediaTime()
                if lastShown > 0 { longestWait = max(longestWait, now - lastShown) }
                lastShown = now
                counted += 1
            }
        }
        lock.unlock()
        drawable?.present()
    }
}
