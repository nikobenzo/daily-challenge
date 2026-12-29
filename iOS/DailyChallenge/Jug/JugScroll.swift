import SwiftUI

/// Whether the screen a jug stands on is being scrolled: a finger is on it, or it still coasts.
///
/// While it is, a jug that only idles is not drawn at all, so the scroll has the phone to itself;
/// the idle goes on from the same pose when the scroll has stopped (`JugStage.waitsForScroll`).
///
/// Not observable, on purpose: no view is worked out again when a scroll starts or stops
/// (docs/ios-performance.md). The screen's scroll view tells this, and this tells the jugs that
/// stand on the screen, which stop and start their own clocks.
@MainActor final class JugScroll {
    private(set) var isMoving = false
    private var jugs: [Jug] = []

    private struct Jug {
        weak var stage: JugStage?
    }

    /// From the screen's scroll view, each time its phase changes. A finger that rests on the
    /// screen counts, and so does a scroll the app itself started.
    func phaseChanged(to phase: ScrollPhase) { set(moving: phase != .idle) }

    func set(moving: Bool) {
        guard moving != isMoving else { return }
        isMoving = moving
        notePerf(moving ? "screen.scrollBegan" : "screen.scrollEnded")
        for jug in jugs { jug.stage?.scrollChanged() }
    }

    func add(_ stage: JugStage) {
        remove(stage)
        jugs.append(Jug(stage: stage))
    }

    /// Also lets go of the jugs that are no more.
    func remove(_ stage: JugStage) {
        jugs.removeAll { $0.stage == nil || $0.stage === stage }
    }
}

extension EnvironmentValues {
    /// The scrolling of the screen this view is on (`PhoneScreen`); nil where nothing scrolls.
    @Entry var jugScroll: JugScroll?
}
