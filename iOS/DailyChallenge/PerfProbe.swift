import Foundation
#if DEBUG
import notify
import UIKit
#endif

// Measuring (docs/ios-performance.md). The screens say when a view's body runs and when the app
// saves, syncs or reloads the widgets; tests and the measuring script read the counts. All of it is
// Debug only: in a Release build `noteUpdate` and `notePerf` are empty and nothing else exists.

/// Notes that a view's body ran. One tap, or one scrolled frame, should run only the bodies that
/// show something different: `SmoothnessTests` and `iOS/scripts/perf-measure.sh` count them.
@MainActor @inline(__always) func noteUpdate(_ view: StaticString) {
    #if DEBUG
    PerfProbe.note(view)
    #endif
}

/// Notes one piece of work that is counted: a save, a sync request, a widget reload.
@MainActor @inline(__always) func notePerf(_ event: StaticString) {
    #if DEBUG
    PerfProbe.note(event)
    #endif
}

#if DEBUG
/// Counts what the app does, and on request writes the counts with the processor time the app has
/// used to a file, so a measurement outside the app can take the difference around one tap.
///
/// It is off until a test turns counting on or the app is launched with `-perf-probe <file>`. Then
/// `notifyutil -p app.daily-challenge.ios.perf.dump` (or `notify_post` from a UI test) writes the
/// file: every count, the processor seconds of the main thread and of the whole app, the memory
/// footprint, and how long the main thread's longest unbroken piece of work was.
@MainActor enum PerfProbe {
    static let dumpNotification = "app.daily-challenge.ios.perf.dump"

    /// Counting is off unless asked for, so an ordinary Debug run pays one comparison per note.
    static var isCounting = false
    private(set) static var counts: [String: Int] = [:]
    private static var marks: [String: [String: Double]] = [:]
    private static var file: URL?
    private static var sequence = 0
    /// Main-thread processor time the probe itself used writing its file, left out of what it reports.
    private static var ownMain: Double = 0
    private static var ownProcess: Double = 0

    // The main thread's work, one stretch at a time: from waking up to going back to sleep.
    private static var passes = 0
    private static var passStartedCPU: Double = 0
    private static var passStartedWall: Double = 0
    private static var inPass = false
    private static var longestCPU: Double = 0
    private static var longestWall: Double = 0
    /// Stretches of main-thread processor time longer than a 120 Hz frame, a 60 Hz frame, 50, 100
    /// and 250 milliseconds.
    private static let thresholds: [(name: String, seconds: Double)] =
        [("over8ms", 0.00833), ("over17ms", 0.01667), ("over50ms", 0.05), ("over100ms", 0.1), ("over250ms", 0.25)]
    private static var over: [String: Int] = [:]

    static func note(_ name: StaticString) {
        guard isCounting else { return }
        counts["\(name)", default: 0] += 1
    }

    static func note(_ name: String, by amount: Int = 1) {
        guard isCounting else { return }
        counts[name, default: 0] += amount
    }

    /// Starts counting from nothing (tests).
    static func startCounting() {
        counts = [:]
        isCounting = true
    }

    /// The first time a named moment of the launch is reached: seconds since the process began, and
    /// the processor seconds the main thread and the app had used by then.
    static func mark(_ name: String) {
        guard file != nil, marks[name] == nil else { return }
        marks[name] = ["wall": Date().timeIntervalSince1970 - processStart, "cpuMain": mainCPU(), "cpuProcess": processCPU()]
    }

    /// `-perf-probe <file>` on a fixture launch: count, watch the main thread and answer the dump
    /// notification. Called once, as the app starts.
    static func startIfAsked(arguments: [String] = ProcessInfo.processInfo.arguments) {
        guard file == nil, arguments.contains("-fixture"), let index = arguments.firstIndex(of: "-perf-probe"),
              index + 1 < arguments.count else { return }
        file = URL(fileURLWithPath: arguments[index + 1])
        isCounting = true
        mark("probe.started")
        watchMainThread()
        var token: Int32 = 0
        notify_register_dispatch(dumpNotification, &token, .main) { _ in
            MainActor.assumeIsolated { dump() }
        }
    }

    // MARK: Driving the app without a touch

    /// `notifyutil -p app.daily-challenge.ios.perf.<name>` does what a finger would, with no test
    /// runner attached. The runner turns accessibility on, and SwiftUI then keeps the screen's
    /// accessibility tree in step with every scrolled frame, which a person without VoiceOver never
    /// pays for (`iOS/scripts/perf-quiet.py`).
    static func drive(_ app: PhoneApp) {
        guard file != nil else { return }
        answer("tab.today") { app.tab = .today }
        answer("tab.journey") { app.tab = .history }
        answer("tab.me") { app.tab = .account }
        answer("tick") { app.tracker.toggle(.walk) }
        answer("pour") { app.tracker.addWater() }
        answer("undo") { app.tracker.undoWater() }
        answer("scroll") { scroll() }
        // A day goes by on the fixture's running clock, and nothing else is done: the app has to
        // notice by itself, as it does at midnight. `daysAway`: two days go by the next time the
        // app is in the background, and it has to show the new day when it is back.
        answer("clock.nextDay") { PhoneFixtures.clockShift += 86_400 }
        answer("clock.daysAway") { PhoneFixtures.daysAway = 2 }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                PhoneFixtures.clockShift += TimeInterval(PhoneFixtures.daysAway) * 86_400
                PhoneFixtures.daysAway = 0
            }
        }
    }

    private static func answer(_ name: String, _ action: @escaping @MainActor () -> Void) {
        var token: Int32 = 0
        notify_register_dispatch("app.daily-challenge.ios.perf.\(name)", &token, .main) { _ in
            MainActor.assumeIsolated { action() }
        }
    }

    private static var scrolling: ScrollDriver?

    /// Moves the screen's scroll view 700 points and back in 1.2 seconds, a frame at a time.
    private static func scroll() {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow), let view = tallestScrollView(in: window) else { return }
        scrolling = ScrollDriver(view)
    }

    private static func tallestScrollView(in view: UIView) -> UIScrollView? {
        var found = (view as? UIScrollView).flatMap { $0.bounds.height > 300 && !$0.isHidden ? $0 : nil }
        for child in view.subviews {
            if let candidate = tallestScrollView(in: child), candidate.bounds.height > (found?.bounds.height ?? 0) { found = candidate }
        }
        return found
    }

    @MainActor private final class ScrollDriver: NSObject {
        private let view: UIScrollView
        private let from: CGFloat
        private let distance: CGFloat
        private var started: CFTimeInterval?

        init(_ view: UIScrollView) {
            self.view = view
            from = view.contentOffset.y
            let lowest = view.contentSize.height + view.adjustedContentInset.bottom - view.bounds.height
            // Down when there is room below, else up.
            distance = lowest - from >= 700 ? 700 : -min(700, from + view.adjustedContentInset.top)
            super.init()
            CADisplayLink(target: self, selector: #selector(step)).add(to: .main, forMode: .common)
        }

        @objc private func step(_ link: CADisplayLink) {
            let began = started ?? link.timestamp
            started = began
            let time = (link.timestamp - began) / 1.2
            guard time < 1 else {
                view.contentOffset.y = from
                link.invalidate()
                return
            }
            view.contentOffset.y = from + distance * (time < 0.5 ? time * 2 : (1 - time) * 2)
            PerfProbe.note("driver.scrolledFrame")
        }
    }

    private static func watchMainThread() {
        let activities: CFRunLoopActivity = [.afterWaiting, .beforeWaiting]
        let observer = CFRunLoopObserverCreateWithHandler(nil, activities.rawValue, true, 0) { _, activity in
            MainActor.assumeIsolated {
                if activity == .afterWaiting {
                    inPass = true
                    passStartedCPU = mainCPU()
                    passStartedWall = ProcessInfo.processInfo.systemUptime
                } else if inPass {
                    inPass = false
                    passes += 1
                    let cpu = mainCPU() - passStartedCPU
                    longestCPU = max(longestCPU, cpu)
                    longestWall = max(longestWall, ProcessInfo.processInfo.systemUptime - passStartedWall)
                    for threshold in thresholds where cpu > threshold.seconds { over[threshold.name, default: 0] += 1 }
                }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    private static func dump() {
        guard let file else { return }
        let main = mainCPU(), process = processCPU()
        sequence += 1
        var snapshot: [String: Any] = [
            "seq": sequence,
            "wall": Date().timeIntervalSince1970 - processStart,
            "cpuMain": main - ownMain,
            "cpuProcess": process - ownProcess,
            "footprint": footprint(),
            "passes": passes,
            "longestPassCPU": longestCPU,
            "longestPassWall": longestWall,
            "counts": counts,
            "marks": marks
        ]
        for threshold in thresholds { snapshot[threshold.name] = over[threshold.name, default: 0] }
        longestCPU = 0
        longestWall = 0
        if let data = try? JSONSerialization.data(withJSONObject: snapshot, options: [.sortedKeys]) {
            try? data.write(to: file, options: .atomic)
        }
        ownMain += mainCPU() - main
        ownProcess += processCPU() - process
    }

    /// Processor seconds the calling thread has used. Called on the main thread only.
    private static func mainCPU() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }

    private static func processCPU() -> Double { Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1e9 }

    /// The memory iOS counts against the app, in bytes.
    private static func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint) : 0
    }

    /// When the process was started, as the system recorded it.
    private static let processStart: Double = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, UInt32(name.count), &info, &size, nil, 0) == 0 else { return Date().timeIntervalSince1970 }
        let started = info.kp_proc.p_starttime
        return Double(started.tv_sec) + Double(started.tv_usec) / 1e6
    }()
}
#endif
