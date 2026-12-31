import AppKit
import Metal
import OSLog
import QuartzCore
import RealityKit
import SwiftUI

// The Mac's port of iOS/DailyChallenge/Jug/JugCanvas.swift: an `NSView` on a `CAMetalLayer` under
// the display link AppKit gives a view from macOS 14 on.

/// The picture of the live jug. It is drawn with RealityKit's `RealityRenderer` into a Metal layer,
/// and only when there is something new to show: a display link runs while the jug moves (60 frames
/// a second for a move or moving water, 30 for the idle loop), stops as soon as it stands still, and
/// does not run at all while the jug cannot be seen. `RealityView` draws every frame of the screen's
/// refresh for as long as it is in a window; it offers no pause and no frame rate.
@available(macOS 15, *)
struct MacJugCanvas: NSViewRepresentable {
    let stage: MacJugStage

    func makeNSView(context: Context) -> MacJugCanvasView { MacJugCanvasView(stage: stage) }

    func updateNSView(_ view: MacJugCanvasView, context: Context) {}

    static func dismantleNSView(_ view: MacJugCanvasView, coordinator: ()) { view.close() }
}

@available(macOS 15, *)
final class MacJugCanvasView: NSView {
    /// Why the clock stands, or nil while it runs.
    enum Rest: String, Equatable {
        case notLoaded = "the model has not loaded"
        case noWindow = "the jug is in no window"
        case appHidden = "the app is hidden"
        case windowHidden = "the jug's window is closed, hidden or covered"
        case hidden = "the jug's screen is not showing, or it is scrolled out of view"
        case still = "nothing moves"
        case cannotDraw = "this Mac cannot draw the jug"
    }

    private let stage: MacJugStage
    private let metal = CAMetalLayer()
    private var renderer: RealityRenderer?
    private var link: CADisplayLink?
    /// The clock's time at the last beat that was taken.
    private var last: CFTimeInterval?
    private var rate = 0
    private(set) var rest: Rest? = .notLoaded
    private var outputs: [(texture: ObjectIdentifier, output: RealityRenderer.CameraOutput)] = []
    private let presenter = Presenter()
    private var failed = false
    /// Frames in a row for which the layer had no picture to draw into.
    private var misses = 0
    /// How often the Mac was asked for something to draw with: a renderer, a picture to draw into.
    /// A jug that could not be drawn asks for nothing more; the tests count on it.
    private(set) var asks = 0
    /// Frames handed to the renderer so far.
    private(set) var drawn = 0
    private var meter = Meter()
    private static let log = Logger(subsystem: "app.daily-challenge.proof", category: "jug")
    /// The layer waits up to a second for a picture to draw into before it says there is none. One
    /// such frame can be a hiccup; after the second in a row the jug stops asking.
    private static let missesAllowed = 2
    /// A display that calls more often than the jug asked for (a link that is not slowed down, a
    /// 120 Hz screen) is answered only this share of a frame's time after the last beat taken, so
    /// the idle loop is drawn 30 times a second and a move 60, whatever the screen does.
    private static let earliest = 0.75

    #if DEBUG
    /// The tests open no window on screen, so they answer for the window: why the jug cannot be seen
    /// there, or nil for a jug in plain sight.
    var sight: (() -> Rest?)?
    #endif

    private enum Failure: Error {
        case nothingToDraw, noMetalDevice, noDrawable, asked(MacJugFault)
    }

    init(stage: MacJugStage) {
        self.stage = stage
        super.init(frame: .zero)
        wantsLayer = true
        // AppKit draws nothing into this layer: every picture in it is one the renderer drew.
        layerContentsRedrawPolicy = .never
        metal.device = MTLCreateSystemDefaultDevice()
        // As on the iPhone, and as RealityKit writes for `RealityView`: sRGB-coded bytes, shown as
        // Display P3, with the ground's colour already multiplied into see-through pixels.
        metal.pixelFormat = .bgra8Unorm_srgb
        metal.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
        metal.isOpaque = false
        metal.framebufferOnly = false
        metal.maximumDrawableCount = Presenter.capacity
        let centre = NotificationCenter.default
        centre.addObserver(self, selector: #selector(seenChanged), name: NSApplication.didHideNotification, object: nil)
        centre.addObserver(self, selector: #selector(seenChanged), name: NSApplication.didUnhideNotification, object: nil)
        stage.wake = { [weak self] in self?.wake() }
        if meter.isOn { presenter.keepsCount() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func makeBackingLayer() -> CALayer { metal }

    /// A click belongs to the SwiftUI view around the picture.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// The clock runs: there is something to draw and the jug can be seen.
    var isRunning: Bool { link.map { !$0.isPaused } ?? false }

    /// The size of the pictures the layer hands out, in pixels.
    var drawableSize: CGSize { metal.drawableSize }
    var pixelFormat: MTLPixelFormat { metal.pixelFormat }
    var colourSpace: CGColorSpace? { metal.colorspace }

    /// The view is leaving for good, or the jug cannot be drawn: the clock and the renderer go.
    func close() {
        link?.invalidate()
        link = nil
        renderer?.entities.removeAll()
        renderer = nil
        outputs.removeAll()
    }

    // MARK: Seen or not

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let centre = NotificationCenter.default
        centre.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        if let window {
            centre.addObserver(self, selector: #selector(seenChanged), name: NSWindow.didChangeOcclusionStateNotification,
                               object: window)
        }
        resize()
        wake()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        resize()
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        resize()
    }

    override func setBoundsSize(_ size: NSSize) {
        super.setBoundsSize(size)
        resize()
    }

    override func viewDidHide() {
        super.viewDidHide()
        wake()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        wake()
    }

    @objc private func seenChanged() { wake() }

    /// The layer's pictures follow the view's size at the screen's own scale.
    private func resize() {
        let scale = window?.backingScaleFactor ?? metal.contentsScale
        if metal.contentsScale != scale { metal.contentsScale = scale }
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        guard size != metal.drawableSize, size.width >= 1, size.height >= 1 else { return }
        metal.drawableSize = size
        outputs.removeAll()
        stage.redraw()
    }

    /// Why the jug is not to be drawn now, whatever it is doing.
    private var unseen: Rest? {
        if failed { return .cannotDraw }
        guard stage.phase == .ready else { return .notLoaded }
        if let outside { return outside }
        return stage.isVisible ? nil : .hidden
    }

    /// What only the view can know: it is in no window, its app is hidden (⌘H), or its window is
    /// closed, miniaturised, on another Space or wholly covered.
    private var outside: Rest? {
        #if DEBUG
        if let sight { return sight() }
        #endif
        guard let window else { return .noWindow }
        if NSApplication.shared.isHidden { return .appHidden }
        if !window.isVisible || !window.occlusionState.contains(.visible) || isHiddenOrHasHiddenAncestor {
            return .windowHidden
        }
        return nil
    }

    /// Something changed: the jug was told something, or it may be seen again. Starts the clock if
    /// there is anything to draw.
    func wake() {
        if let unseen {
            pause(unseen)
            return
        }
        if link == nil {
            let beat = Beat()
            beat.view = self
            // The view's own link follows the display the view is on, and is not called while the
            // view is on none.
            let link = displayLink(target: beat, selector: #selector(Beat.tick))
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
        guard wanted != rate, wanted > 0 else { return }
        rate = wanted
        let frames = Float(wanted)
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: frames, maximum: frames, preferred: frames)
    }

    // MARK: Drawing

    /// One beat of the clock, at the time the display will show what is drawn now. The display link
    /// calls this; the tests, which have no display, call it themselves.
    func beat(at now: CFTimeInterval) {
        if let unseen {
            pause(unseen)
            return
        }
        // Making the renderer and drawing its first frame each hold the main thread for some
        // hundredths of a second. They take a beat each, so a click is answered in between.
        if renderer == nil, !failed {
            makeRenderer()
            return
        }
        if let last, rate > 0, now - last < Self.earliest / Double(rate) { return }
        let seconds = last.map { max(0, now - $0) } ?? 0
        last = now
        if !stage.hasDrawn { stage.presented(presenter.presented) }
        let beat = stage.tick(seconds)
        if beat.draws { draw(seconds) }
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
            guard metal.device != nil, stage.fault != .layer else { throw Failure.noMetalDevice }
            if stage.fault == .renderer { throw Failure.asked(.renderer) }
            guard let renderer = try stage.makeRenderer() else { throw Failure.nothingToDraw }
            self.renderer = renderer
        } catch {
            cannotDraw(error)
        }
    }

    private func draw(_ seconds: TimeInterval) {
        guard !failed, let renderer, metal.drawableSize.width >= 1 else { return }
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
                drawn += 1
            } catch {
                presenter.giveBack()
                throw error
            }
        } catch {
            cannotDraw(error)
        }
    }

    /// The picture the jug shows now, drawn once more into a texture that can be read back. The
    /// popup probe asks for it: a window's own rendering (`cacheDisplay`) holds nothing of a Metal
    /// layer, so its captures would show an empty slot where the jug stands. Nil before the first
    /// frame and where the jug cannot be drawn. Nothing of the app's own screens calls this.
    func picture() async -> CGImage? {
        guard !failed, drawn > 0, let renderer, let device = metal.device else { return nil }
        let width = Int(metal.drawableSize.width), height = Int(metal.drawableSize.height)
        guard width > 0, height > 0 else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: metal.pixelFormat, width: width,
                                                                  height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = device.hasUnifiedMemory ? .shared : .managed
        guard let texture = device.makeTexture(descriptor: descriptor),
              let output = try? RealityRenderer.CameraOutput(.singleProjection(colorTexture: texture)) else { return nil }
        // No time passes, so the jug stays as it is; twice, as the skeleton reaches the mesh on an update.
        for _ in 0..<2 {
            let done = await withCheckedContinuation { (waiting: CheckedContinuation<Bool, Never>) in
                do {
                    try renderer.updateAndRender(deltaTime: 0, cameraOutput: output, onComplete: { _ in waiting.resume(returning: true) })
                } catch {
                    waiting.resume(returning: false)
                }
            }
            guard done else { return nil }
        }
        if texture.storageMode == .managed { Self.bringBack(texture, on: device) }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        // Blue, green, red, alpha, the colour already multiplied by alpha, read as the layer reads it.
        let layout = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let space = metal.colorspace ?? CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: space, bitmapInfo: layout, provider: provider, decode: nil, shouldInterpolate: true,
                       intent: .defaultIntent)
    }

    /// A Mac whose graphics chip has memory of its own: the picture is fetched from it before it is read.
    private static func bringBack(_ texture: any MTLTexture, on device: any MTLDevice) {
        guard let commands = device.makeCommandQueue()?.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else { return }
        blit.synchronize(resource: texture)
        blit.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
    }

    /// Without a picture the still picture takes the jug's place, once and for good: the clock and
    /// the renderer go, nothing is asked of the Mac again, and the stage lets the model go.
    private func cannotDraw(_ error: any Error) {
        guard !failed else { return }
        failed = true
        rest = .cannotDraw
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

    /// The display link keeps its target; this keeps the link from keeping the view. A view that
    /// went without being closed takes its link with it at the next call.
    @MainActor private final class Beat: NSObject {
        weak var view: MacJugCanvasView?

        @objc func tick(_ link: CADisplayLink) {
            guard let view else {
                link.invalidate()
                return
            }
            view.beat(at: link.targetTimestamp)
        }
    }

    /// Says in the log how many frames were drawn and shown each second, the longest wait between
    /// two of them, and when and why the clock stops: how "nothing is drawn while the jug is not
    /// seen" and "30 frames a second idling, 60 in a move" are checked in the real popup, which no
    /// test can open. Off unless the app is started with `-JugMeter YES` (or the default is set).
    private struct Meter {
        let isOn = UserDefaults.standard.bool(forKey: "JugMeter")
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
@available(macOS 15, *)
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
