import ChallengeCore
import SwiftUI

/// The five stage tones of the journey map: soft at the Spark, strongest at the Summit. Every
/// tone is a mix of two of the six brand colours (docs/brand.md), so the map adds no new hue.
///
/// "Light to dark" is how the path reads on the Light ground: Glacier, through Cobalt, to a
/// Cobalt deepened with Ink. On the Dark ground the same ramp would sink into the Ink, so there
/// it runs the other way, from Cobalt up to a Glacier lifted with Pearl: the Summit is the
/// strongest tone against the ground in both.
enum JourneyTone {
    typealias Pair = Brand.Tone.Pair
    typealias Stage = Challenge.Progress.Stage

    struct Tones {
        /// A finished step, and the path already walked.
        let strong: Pair
        /// The tick on `strong`.
        let onStrong: Pair
        /// A step to come, and the path ahead: the track colour with a little of `strong` in it.
        let faint: Pair
        /// The flat shape of a badge still to earn: a step deeper than `faint`, so it stands off
        /// the path it sits on.
        let shape: Pair
        let onShape: Pair
    }

    private static let ink = 0x101B34, cobalt = 0x123CF0, glacier = 0xAACDFF, pearl = 0xF8F9FC

    /// `t` of the way from one sRGB hex colour to another.
    static func mix(_ from: Int, _ to: Int, _ t: Double) -> Int {
        func channel(_ shift: Int) -> Int {
            let a = Double((from >> shift) & 0xFF), b = Double((to >> shift) & 0xFF)
            return Int((a + (b - a) * t).rounded()) << shift
        }
        return channel(16) | channel(8) | channel(0)
    }

    private static let strongLight = [glacier, mix(glacier, cobalt, 0.35), mix(glacier, cobalt, 0.7), cobalt, mix(cobalt, ink, 0.5)]
    private static let strongDark = [cobalt, mix(cobalt, glacier, 0.3), mix(cobalt, glacier, 0.6), glacier, mix(glacier, pearl, 0.6)]
    private static let onLight = [ink, ink, pearl, pearl, pearl]
    private static let onDark = [pearl, pearl, ink, ink, ink]
    /// How much of the stage's tone the path ahead carries.
    private static let hint = 0.22

    static func tones(_ stage: Stage) -> Tones {
        let index = stage.index - 1
        return Tones(
            strong: (strongLight[index], strongDark[index]),
            onStrong: (onLight[index], onDark[index]),
            faint: (mix(Brand.Tone.track.light, strongLight[index], hint), mix(Brand.Tone.track.dark, strongDark[index], hint)),
            shape: (mix(Brand.Tone.track.light, strongLight[index], 0.5), mix(Brand.Tone.track.dark, strongDark[index], 0.5)),
            onShape: (ink, stage == .stride || stage == .summit ? ink : pearl))
    }

    static func strong(_ stage: Stage) -> Color { Brand.role(tones(stage).strong) }
    static func onStrong(_ stage: Stage) -> Color { Brand.role(tones(stage).onStrong) }
    static func faint(_ stage: Stage) -> Color { Brand.role(tones(stage).faint) }
    static func onShape(_ stage: Stage) -> Color { Brand.role(tones(stage).onShape) }
    static func shape(_ stage: Stage) -> Color { Brand.role(tones(stage).shape) }
}
