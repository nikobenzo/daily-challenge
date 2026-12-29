import Foundation
import Observation
import SwiftUI

/// Whether the phone asks the jug to spare it: Low Power Mode is on, or the phone is hot (a thermal
/// state of serious or critical). `JugCharacterView` then shows its cheapest presentation: the jug
/// stands still, no water flies, and it is drawn only when something changes
/// (`JugDirector.saving`).
@MainActor @Observable
final class JugPower: NSObject {
    /// What the phone reports.
    struct Reading: Equatable, Sendable {
        var lowPowerMode = false
        var thermalState = ProcessInfo.ThermalState.nominal

        var asksToSave: Bool { lowPowerMode || thermalState == .serious || thermalState == .critical }
    }

    /// The phone's own state.
    static let shared = JugPower()

    private(set) var isSaving: Bool
    @ObservationIgnored private let forced: Bool
    @ObservationIgnored private let read: @MainActor () -> Reading

    /// Tests hand in their own notification centre and their own reading. `forced` saves whatever
    /// the phone says: a Debug build launched with `-jug-low-power`.
    init(centre: NotificationCenter = .default, forced: Bool = JugPower.forcedByLaunch,
         read: @escaping @MainActor () -> Reading = JugPower.phone) {
        self.forced = forced
        self.read = read
        isSaving = forced || read().asksToSave
        super.init()
        // Both are posted on whatever thread the system likes.
        centre.addObserver(self, selector: #selector(changed), name: .NSProcessInfoPowerStateDidChange, object: nil)
        centre.addObserver(self, selector: #selector(changed), name: ProcessInfo.thermalStateDidChangeNotification,
                           object: nil)
    }

    /// Reads the phone's state again.
    func refresh() {
        let saving = forced || read().asksToSave
        if saving != isSaving { isSaving = saving }
    }

    @objc private nonisolated func changed() {
        Task { @MainActor [weak self] in self?.refresh() }
    }

    nonisolated static func phone() -> Reading {
        Reading(lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
                thermalState: ProcessInfo.processInfo.thermalState)
    }

    nonisolated static var forcedByLaunch: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-jug-low-power")
        #else
        false
        #endif
    }
}

extension EnvironmentValues {
    /// Set to show the jug's saving presentation, or its full one, whatever the phone reports. Nil:
    /// the phone decides (`JugPower.shared`).
    @Entry var jugSavingOverride: Bool?
}
