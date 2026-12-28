import ChallengeCore
import SwiftUI

/// The morning after a missed day: which day slipped, that the streak starts again today, and what
/// a missed day never takes away. Kind and plain: no red, no blame, and it can be put away.
struct TodayAfterMiss: View {
    let miss: Challenge.Progress.AfterMiss
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "arrow.uturn.forward.circle.fill").font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Brand.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(TodayWords.slipped(miss)).brandText(.headline).foregroundStyle(Brand.text)
                    Text(TodayWords.restart(miss)).brandText(.body).foregroundStyle(Brand.text)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Still yours").brandText(.label).foregroundStyle(Brand.textSecondary)
                FlowLayout(spacing: 8) {
                    ForEach(TodayWords.kept(miss), id: \.self) { line in
                        Chip(symbol: "checkmark", text: line, tone: .soft)
                    }
                }
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                if let toBeat = TodayWords.toBeat(miss) {
                    Text(toBeat).brandText(.footnote).foregroundStyle(Brand.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Still yours: " + (TodayWords.kept(miss) + [TodayWords.toBeat(miss)].compactMap { $0 })
                .joined(separator: ", "))
            Button("Got it", action: dismiss)
                .buttonStyle(SecondaryPillStyle(size: .compact, expands: false))
                .accessibilityHint("Puts this note away for today")
                .accessibilityIdentifier("today-after-miss-dismiss")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Brand.surface))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-after-miss")
    }
}
