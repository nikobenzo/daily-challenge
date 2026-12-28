#if DEBUG
import SwiftUI

/// Every brand piece on one screen, to hold beside the design's system sheet. Debug builds only:
/// launch with `-fixture today -brand-gallery` (add `-fixture-scroll-to brand-pictograms` for the
/// second half). See docs/brand.md.
struct BrandGallery: View {
    @State private var tab = PhoneTab.today
    @State private var appearance = "Light"
    @State private var glasses = 3
    @State private var reminders = true
    @State private var quiet = false

    var body: some View {
        PhoneScreen {
            VStack(alignment: .leading, spacing: 4) {
                BrandLogo(layout: .stacked, size: 30)
                Text("Day 12").brandText(.display).padding(.top, 12)
                MetricText(value: "3,150", unit: "ml")
                Text("2 glasses to go").brandText(.body).foregroundStyle(Brand.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)

            HStack(spacing: 12) {
                Button("+ 450 ml") {}.buttonStyle(PrimaryPillStyle())
                Button("Undo") {}.buttonStyle(SecondaryPillStyle())
            }
            HStack(spacing: 12) {
                Button("Save") {}.buttonStyle(PrimaryPillStyle(size: .compact)).disabled(true)
                Button("Delete") {}.buttonStyle(SecondaryPillStyle(size: .compact, tone: .danger))
                Button {} label: { Image(systemName: "ellipsis") }.buttonStyle(IconButtonStyle())
                    .accessibilityLabel("More")
            }

            RowGroup {
                SectionSeparator()
                GoalRow(pictogram: .drop, name: "Water", state: .empty, tint: Brand.text)
                SectionSeparator()
                GoalRow(pictogram: .drop, name: "Water", detail: "3,150 of 4,000 ml", state: .progress(0.79))
                SectionSeparator()
                GoalRow(pictogram: .drop, name: "Water", state: .done)
                SectionSeparator()
                GoalRow(pictogram: .shoe, name: "Walk", detail: "45 min", state: .missed)
                SectionSeparator()
            }

            HStack(spacing: 10) {
                Chip(text: "Day 12")
                Chip(symbol: "checkmark", text: "Complete", tone: .accent)
                Chip(text: "Today", tone: .soft)
                Chip(symbol: "exclamationmark", text: "Missed", tone: .danger)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                RingGauge(pictogram: .drop, label: "Water", state: .progress(0.56), showsPercent: true)
                RingGauge(pictogram: .kettlebell, label: "Workout", state: .done)
                RingGauge(pictogram: .shoe, label: "Walk", state: .pending)
                RingGauge(pictogram: .apple, label: "Diet", state: .missed)
                ProgressRing(value: 0.79, showsPercent: true).frame(maxWidth: .infinity)
            }
            ProgressBar(value: 0.79)

            BrandTabBar(selection: $tab).padding(.horizontal, -Brand.Metric.margin)

            HStack(spacing: 12) {
                ForEach(Array(palette.enumerated()), id: \.offset) { _, colour in
                    Circle().fill(colour)
                        .overlay(Circle().strokeBorder(Brand.outline, lineWidth: 1))
                        .frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
                }
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 16) {
                SectionLabel(text: "Pictograms")
                FlowLayout(spacing: 14) {
                    ForEach(GoalPictogram.allCases, id: \.self) { PictogramView($0, size: 32) }
                }
                SectionLabel(text: "Controls")
                BrandSegmented(title: "Appearance", selection: $appearance,
                               options: ["System", "Light", "Dark"].map { ($0, $0) })
                BrandStepper(value: $glasses, range: 1...9) { Text("\(glasses) glasses").brandText(.body) }
                Toggle(isOn: $reminders) { Text("Water reminders").brandText(.bodyStrong) }
                    .toggleStyle(BrandToggleStyle())
                Toggle(isOn: $quiet) { Text("Quiet hours").brandText(.bodyStrong) }
                    .toggleStyle(BrandToggleStyle())
                HStack(spacing: 10) {
                    Button("450 ml") {}.buttonStyle(ChoiceChipStyle(selected: true))
                    Button("500 ml") {}.buttonStyle(ChoiceChipStyle(selected: false))
                    Button("Forgot password?") {}.buttonStyle(TextLinkStyle())
                }
                Text("New extra").brandText(.body).foregroundStyle(Brand.textSecondary)
                    .padding(.horizontal, 20).frame(maxWidth: .infinity, alignment: .leading)
                    .brandField(focused: true)
                FieldError(text: "Use a name of 1 to 20 characters.")
                SectionLabel(text: "Type")
                ForEach(Brand.TextStyle.allCases.filter { $0 != .hero }, id: \.self) { style in
                    Text("\(String(describing: style)) \(Int(style.size))").brandText(style).lineLimit(1)
                }
                BrandLogo(layout: .inline, size: 22)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .id("brand-pictograms")
        }
    }

    private var palette: [Color] {
        [Brand.Palette.ink, Brand.Palette.cobalt, Brand.Palette.glacier, Brand.Palette.mist,
         Brand.Palette.vermilion, Brand.Palette.pearl]
    }
}
#endif
