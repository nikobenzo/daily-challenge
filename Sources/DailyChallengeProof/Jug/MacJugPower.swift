import Foundation
import Observation
import SwiftUI

/// Whether the Mac asks the jug to spare it: Low Power Mode is on, or the Mac is hot (a thermal
/// state of serious or critical). `MacJugView` then shows its cheapest presentation: the jug stands
/// still, no water flies, and it is drawn only when something changes (`JugDirector.saving`).
/// The Mac's `JugPower` (iOS/DailyChallenge/Jug/JugPower.swift).
@MainActor @Observable
final class MacJugPower: NSObject {
    /// What the Mac reports.
    struct Reading: Equatable, Sendable {
        var lowPowerMode = false
        var thermalState = ProcessInfo.ThermalState.nominal

        var asksToSave: Bool { lowPowerMode || thermalState == .serious || thermalState == .critical }
    }

    /// The Mac's own state.
    static let shared = MacJugPower()

    private(set) var isSaving: Bool
    @ObservationIgnored private let read: @MainActor () -> Reading

    /// Tests hand in their own notification centre and their own reading.
    init(centre: NotificationCenter = .default, read: @escaping @MainActor () -> Reading = MacJugPower.mac) {
        self.read = read
        isSaving = read().asksToSave
        super.init()
        // Both are posted on whatever thread the system likes.
        centre.addObserver(self, selector: #selector(changed), name: .NSProcessInfoPowerStateDidChange, object: nil)
        centre.addObserver(self, selector: #selector(changed), name: ProcessInfo.thermalStateDidChangeNotification,
                           object: nil)
    }

    /// Reads the Mac's state again.
    func refresh() {
        let saving = read().asksToSave
        if saving != isSaving { isSaving = saving }
    }

    @objc private nonisolated func changed() {
        Task { @MainActor [weak self] in self?.refresh() }
    }

    nonisolated static func mac() -> Reading {
        Reading(lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
                thermalState: ProcessInfo.processInfo.thermalState)
    }
}

extension EnvironmentValues {
    /// Set to show the jug's saving presentation, or its full one, whatever the Mac reports. Nil:
    /// the Mac decides (`MacJugPower.shared`).
    @Entry var jugSavingOverride: Bool?
}
