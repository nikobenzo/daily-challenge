import SwiftUI

/// The Mac's flat jug and completion effect (Sources/DailyChallengeProof/Shared: `JugDrawing`,
/// `WaterJugView`, `CompletionEffect`) are compiled into the iPhone app and its widgets unchanged,
/// and read their colours from `Theme`. On the iPhone `Theme` is only this bridge, which hands
/// them brand colours; the Mac keeps its own `Theme` (Sources/DailyChallengeProof/Shared/Theme.swift,
/// which the iPhone targets no longer compile).
///
/// New iPhone code uses `Brand`, never `Theme`.
enum Theme {
    static let textPrimary = Brand.text
    static let solidGlass = Brand.ground
    static let water = Brand.accent
    static let done = Brand.accent
    static let doneText = Brand.text
    /// The flat jug's outline and its empty glass.
    static let jugOutline = Brand.outline
    static let jugGlass = Brand.role(light: 0xE8EDF5, dark: 0x1D2946)
    /// Flat cobalt water: the brand has no gradients.
    static var jugGradient: LinearGradient {
        LinearGradient(colors: [Brand.accent, Brand.accent], startPoint: .top, endPoint: .bottom)
    }

    enum Fonts {
        static let appName = Brand.Font.bodyStrong
        static let pill = Brand.Font.bodyStrong
    }

    enum Size {
        /// The flat jug's drawing size.
        static let jug = CGSize(width: 88, height: 112)
    }
}
