import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// The water hero: the live jug on the left, and on the right the day's amount, its goal and the
/// pour button, with Undo and the custom pour as the quieter controls under it. At accessibility
/// text sizes the amount and the controls stack below the jug.
struct TodayWaterHero: View {
    @Bindable var tracker: TrackerModel
    let feel: TodayFeel
    /// The day is complete: the jug looks happy.
    let dayComplete: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The width the hero has: the jug takes half of it, up to its full size.
    @State private var width: CGFloat = 362

    /// The jug's slot height on Today, on a phone wide enough for it.
    static let jugHeight: CGFloat = 194

    private var jugHeight: CGFloat {
        let widest = typeSize.isAccessibilitySize ? width * 0.7 : width * 0.52
        let slot = JugCharacterView.slot
        return min(Self.jugHeight, max(120, widest * slot.height / slot.width))
    }

    var body: some View {
        let _ = noteUpdate("TodayWaterHero")
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        layout {
            jug.frame(maxWidth: stacked ? .infinity : nil)
            VStack(alignment: .leading, spacing: 10) {
                TodayWaterAmount(tracker: tracker)
                TodayWaterControls(tracker: tracker, feel: feel)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private var jug: some View {
        let summary = tracker.summary
        let layout = JugCharacterView.Layout(height: jugHeight)
        // The rows are below the hero; the jug glances down toward the one that just closed.
        let look = feel.lookingAtRow.map { row in
            CGPoint(x: layout.slot.width * 1.1, y: layout.slot.height * 1.5 + CGFloat(row) * Brand.Metric.row)
        }
        return JugCharacterView(millilitres: summary?.waterMillilitres ?? 0,
                                goal: summary?.targets.water.goal ?? Challenge.Targets.standard.water.goal,
                                height: jugHeight, cue: feel.cue, expression: dayComplete ? .happy : .open, lookAt: look)
            .accessibilityIdentifier("water-jug")
    }
}

/// "3,150 ml" with "of 4,000" under it, against the selected day's goal. The count rolls as it
/// changes.
struct TodayWaterAmount: View {
    let tracker: TrackerModel
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.trackerReduceMotionOverride) private var reduceMotionOverride
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }

    var body: some View {
        let _ = noteUpdate("TodayWaterAmount")
        let ml = tracker.summary?.waterMillilitres ?? 0
        let complete = tracker.summary?.waterComplete == true
        let goal = tracker.summary?.targets.water.goal ?? Challenge.Targets.standard.water.goal
        VStack(alignment: .leading, spacing: 0) {
            MetricText(value: ml.formatted(), unit: "ml")
                .minimumScaleFactor(0.5)
                .contentTransition(reduceMotion ? .identity : .numericText(value: Double(ml)))
                .animation(reduceMotion ? nil : Brand.Motion.progress, value: ml)
            Text("of \(goal.formatted())").brandText(.title2).fontWeight(.medium).monospacedDigit()
                .foregroundStyle(complete ? Brand.accent : Brand.textSecondary)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(ml) of \(goal.formatted()) millilitres")
        .accessibilityIdentifier("water-total")
    }
}

/// "+ 450 ml" (the selected day's glass), and under it Undo and the custom pour.
struct TodayWaterControls: View {
    @Bindable var tracker: TrackerModel
    let feel: TodayFeel
    @State private var showingCustom = false
    @State private var customAmount = ""

    var body: some View {
        let _ = noteUpdate("TodayWaterControls")
        VStack(spacing: 8) {
            add
            HStack(spacing: 8) {
                Button("Undo") { feel.perform(on: tracker, row: 0) { tracker.undoWater() } }
                    .buttonStyle(SecondaryPillStyle(size: .compact))
                    .disabled(!tracker.canUndo)
                    .accessibilityLabel("Undo latest water pour")
                    .accessibilityIdentifier("water-undo")
                Button { customAmount = ""; showingCustom = true } label: { Image(systemName: "ellipsis") }
                    .buttonStyle(IconButtonStyle(size: Brand.Metric.pillCompact))
                    .disabled(!tracker.canEdit)
                    .accessibilityLabel("Custom pour")
                    .accessibilityIdentifier("water-custom")
            }
        }
        .alert("Custom pour", isPresented: $showingCustom) {
            TextField("Amount in ml", text: $customAmount).keyboardType(.numberPad)
            Button("Cancel", role: .cancel) {}
            Button("Add") { feel.perform(on: tracker, row: 0) { tracker.addCustomWater(customAmount) } }
        } message: {
            Text("Whole millilitres, such as 250.")
        }
    }

    /// Primary until the goal is met, then the quieter outlined pill.
    @ViewBuilder private var add: some View {
        let glass = tracker.summary?.targets.water.glass ?? Challenge.Targets.standard.water.glass
        let label = Text("+ \(glass.formatted()) ml").monospacedDigit().minimumScaleFactor(0.55)
        let pour = { feel.perform(on: tracker, row: 0) { tracker.addWater() } }
        Group {
            if tracker.summary?.waterComplete == true {
                Button(action: pour) { label }.buttonStyle(SecondaryPillStyle())
            } else {
                Button(action: pour) { label }.buttonStyle(PrimaryPillStyle())
            }
        }
        .disabled(!tracker.canEdit)
        .accessibilityLabel("Add \(glass.formatted()) millilitres of water")
        .accessibilityIdentifier("water-add")
    }
}
