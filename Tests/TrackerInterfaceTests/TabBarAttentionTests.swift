import AppKit
import ChallengeSyncKit
import SwiftUI
import Testing
@testable import DailyChallengeProof

/// Sync's state is said in full only on Me. While it needs looking at, Me's tab says so from
/// every screen: a red dot on its glyph, and the reason for VoiceOver and the tooltip.
@MainActor @Suite struct TabBarAttentionTests {
    @Test func meCarriesAMarkOnlyWhileSyncNeedsLookingAt() {
        #expect(SyncMarkedTabBar.note(.unavailable(pending: 2, error: "offline")) == "sync needs attention")
        #expect(SyncMarkedTabBar.note(.synced(at: .now, clockWarning: true)) == "check this Mac's clock")
        let calm: [SyncState] = [.localOnly, .checking(pending: 1), .savedLocally(pending: 1), .awaitingCheck,
                                 .synced(at: .now, clockWarning: false)]
        for state in calm {
            #expect(SyncMarkedTabBar.note(state) == nil, "\(state) is nothing to look at")
        }
    }

    @Test func theMarkIsARedDotAndIsGoneWhenAllIsWell() throws {
        for (dark, marked) in [(false, true), (true, true), (false, false), (true, false)] {
            let bar = TabBar(selection: .constant(.today), attention: marked ? [.me: "sync needs attention"] : [:])
                .frame(width: Theme.Size.panelWidth)
                .background(Theme.ground)
            let host = NSHostingView(rootView: bar)
            host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            host.frame = CGRect(origin: .zero, size: host.fittingSize)
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            // Vermilion, the brand's red: no other part of the tab bar wears it.
            var red = 0, rightmost = 0
            for y in 0..<bitmap.pixelsHigh {
                for x in 0..<bitmap.pixelsWide {
                    guard let colour = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                          abs(colour.redComponent - 0.93) < 0.07, abs(colour.greenComponent - 0.22) < 0.07,
                          abs(colour.blueComponent - 0.15) < 0.07 else { continue }
                    red += 1
                    rightmost = max(rightmost, x)
                }
            }
            let name = "\(dark ? "dark" : "light"), \(marked ? "marked" : "calm")"
            if marked {
                #expect(red > 40, "\(name): a red dot is drawn (\(red) pixels)")
                #expect(rightmost > bitmap.pixelsWide * 2 / 3, "\(name): it is on Me, the last tab")
            } else {
                #expect(red == 0, "\(name): no red without a reason (\(red) pixels)")
            }
            if marked, let output = ProcessInfo.processInfo.environment["DAILY_CHALLENGE_SNAPSHOT_DIR"] {
                let file = URL(fileURLWithPath: output).appendingPathComponent("tab-bar-attention-\(dark ? "dark" : "light").png")
                try bitmap.representation(using: .png, properties: [:])?.write(to: file)
            }
        }
    }
}
