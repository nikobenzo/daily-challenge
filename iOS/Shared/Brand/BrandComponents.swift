import SwiftUI

// The brand's reusable pieces, as the design's system sheet shows them (docs/brand.md): flat
// pills, rows with hairlines, rings, a bar. They draw the same in the app and in the widgets, and
// take their colours from `Brand` roles, so Light and Dark need no switch.

// MARK: Separators

/// The hairline between rows and between a screen's sections.
struct SectionSeparator: View {
    var body: some View {
        Brand.separator.frame(height: Brand.Metric.hairline).accessibilityHidden(true)
    }
}

// MARK: Buttons

/// How tall a pill is: `compact` among other content, `regular` for a screen's action, `large`
/// for the one action a screen is about.
enum PillSize {
    case compact, regular, large

    var height: CGFloat {
        switch self {
        case .compact: Brand.Metric.pillCompact
        case .regular: Brand.Metric.pill
        case .large: Brand.Metric.pillLarge
        }
    }

    var style: Brand.TextStyle {
        switch self {
        case .compact: .bodyStrong
        case .regular, .large: .headline
        }
    }
}

/// The primary action: a filled accent pill (Cobalt with Pearl text in Light, Glacier with Ink in
/// Dark). Disabled, it is a flat `inactive` pill with secondary text, not a faded blue.
struct PrimaryPillStyle: ButtonStyle {
    var size = PillSize.regular
    /// Fills the width it is offered; false hugs its label.
    var expands = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        PillLabel(configuration: configuration, size: size, expands: expands)
            .foregroundStyle(isEnabled ? Brand.onAccent : Brand.textSecondary)
            .background(Capsule(style: .circular).fill(isEnabled ? Brand.accent : Brand.inactive))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Capsule(style: .circular))
    }
}

/// A secondary action: an outlined pill in the text colour. `tone: .danger` draws it in the
/// text-safe red for destructive actions.
struct SecondaryPillStyle: ButtonStyle {
    enum Tone { case normal, accent, danger }

    var size = PillSize.regular
    var expands = true
    var tone = Tone.normal
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let colour = tone == .danger ? Brand.danger : tone == .accent ? Brand.accent : Brand.text
        PillLabel(configuration: configuration, size: size, expands: expands)
            .foregroundStyle(colour)
            .background(Capsule(style: .circular).strokeBorder(colour, lineWidth: Brand.Metric.stroke))
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
            .contentShape(Capsule(style: .circular))
    }
}

/// A pill's label: one line that shrinks before it truncates, at the size's height (which grows
/// with Dynamic Type).
private struct PillLabel: View {
    let configuration: ButtonStyleConfiguration
    let size: PillSize
    let expands: Bool
    @ScaledMetric(relativeTo: .title3) private var scale = 1.0

    var body: some View {
        configuration.label
            .brandText(size.style)
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, size == .compact ? 18 : 24)
            .frame(maxWidth: expands ? .infinity : nil)
            .frame(minHeight: size.height * min(scale, 1.6))
    }
}

/// A round icon-only button (undo, custom pour, sync, previous month). Flat `surface` fill;
/// `selected` fills it with the accent. Callers add the accessibility label.
struct IconButtonStyle: ButtonStyle {
    var size: CGFloat = 44
    var selected = false
    /// An outlined circle on the ground instead of the filled one.
    var outlined = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size * 0.4, weight: .bold))
            .foregroundStyle(selected ? Brand.onAccent : Brand.text)
            .frame(width: size, height: size)
            .background {
                if outlined && !selected {
                    Circle().strokeBorder(Brand.text, lineWidth: Brand.Metric.stroke)
                } else {
                    Circle().fill(selected ? Brand.accent : Brand.surface)
                }
            }
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
            .contentShape(Circle())
    }
}

/// No chrome of its own: the label is the control (a goal pill, a row). It only dims while
/// pressed, and, unlike `.plain`, leaves a disabled label as drawn, so a read-only state can
/// have its own look.
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// A number stepped down and up by two round buttons, in place of the grey system stepper.
/// VoiceOver and Switch Control get a real stepper with the same label; add
/// `.accessibilityValue` for the spoken value.
struct BrandStepper<Label: View>: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1
    @ViewBuilder var label: Label

    var body: some View {
        HStack(spacing: 10) {
            label
            Spacer(minLength: 8)
            Button { value = max(range.lowerBound, value - step) } label: { Image(systemName: "minus") }
                .buttonStyle(IconButtonStyle()).disabled(value <= range.lowerBound)
            Button { value = min(range.upperBound, value + step) } label: { Image(systemName: "plus") }
                .buttonStyle(IconButtonStyle()).disabled(value >= range.upperBound)
        }
        .accessibilityRepresentation { Stepper(value: $value, in: range, step: step) { label } }
    }
}

/// A flat switch in the brand's colours, in place of the system one, whose white knob is lost on
/// the light accent in Dark. The whole row is the control; VoiceOver and Switch Control get a
/// real switch with the same label.
struct BrandToggleStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 12) {
                configuration.label
                Spacer(minLength: 8)
                Capsule(style: .circular)
                    .fill(configuration.isOn ? Brand.accent : Brand.inactive)
                    .frame(width: 52, height: 32)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(configuration.isOn ? Brand.onAccent : Brand.textSecondary).padding(4)
                    }
                    .animation(reduceMotion ? nil : Brand.Motion.quick, value: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(QuietButtonStyle())
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// A text link in the accent colour (Create account, Back to sign in).
struct TextLinkStyle: ButtonStyle {
    var color: Color = Brand.accent
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brandText(.bodyStrong)
            .foregroundStyle(color)
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
            .contentShape(Rectangle())
    }
}

/// A choice among a few (presets, repeat rules): an outlined capsule that fills with the accent
/// once selected.
struct ChoiceChipStyle: ButtonStyle {
    let selected: Bool
    @ScaledMetric(relativeTo: .subheadline) private var height = 40.0

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brandText(.bodyStrong)
            .foregroundStyle(selected ? Brand.onAccent : Brand.text)
            .padding(.horizontal, 16)
            .frame(minHeight: max(height, 40))
            .background {
                if selected { Capsule(style: .circular).fill(Brand.accent) }
                else { Capsule(style: .circular).strokeBorder(Brand.outline, lineWidth: Brand.Metric.stroke) }
            }
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule(style: .circular))
    }
}

// MARK: Chips and small marks

/// A small flat label with an optional glyph: "Day 12", "Today", a count.
struct Chip: View {
    enum Tone { case quiet, accent, soft, danger }

    var symbol: String?
    var text: String?
    var tone = Tone.quiet

    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .heavy)) }
            if let text { Text(text).brandText(.label).monospacedDigit() }
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, text == nil ? 8 : 12)
        .frame(minHeight: 30)
        .background(Capsule(style: .circular).fill(fill))
        .fixedSize()
    }

    private var fill: Color {
        switch tone {
        case .quiet, .danger: Brand.surface
        case .accent: Brand.accent
        case .soft: Brand.accentSoft
        }
    }

    private var foreground: Color {
        switch tone {
        case .quiet: Brand.text
        case .accent: Brand.onAccent
        case .soft: Brand.onAccentSoft
        case .danger: Brand.danger
        }
    }
}

/// A quiet heading over a group of rows or controls ("Your daily five", "Repeat").
struct SectionLabel: View {
    let text: String
    var color: Color = Brand.textSecondary

    var body: some View {
        Text(text).brandText(.label).foregroundStyle(color)
    }
}

/// "Late" beside a carried-over extra's title. Hidden from VoiceOver; the row adds ", late" to
/// its spoken label instead.
struct LateMarker: View {
    var font: Font = Brand.Font.label

    var body: some View {
        Text("Late").font(font).foregroundStyle(Brand.danger)
            .lineLimit(1).fixedSize()
            .accessibilityHidden(true)
    }
}

/// Error text below a field, in the text-safe red with an exclamation mark.
struct FieldError: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.circle.fill")
            .brandText(.footnote)
            .foregroundStyle(Brand.danger)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .accessibilityLabel("Error: \(text)")
    }
}

// MARK: Progress

/// A ring that fills clockwise from the top, optionally with its percentage in the middle.
/// `value` is 0...1.
struct ProgressRing: View {
    let value: Double
    var diameter: CGFloat = Brand.Metric.ring
    var lineWidth: CGFloat = Brand.Metric.ringStroke
    var showsPercent = false
    var tint: Color = Brand.accent

    var body: some View {
        let clamped = min(1, max(0, value))
        ZStack {
            Circle().stroke(Brand.track, lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0.001, clamped))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(clamped > 0 ? 1 : 0)
            if showsPercent {
                Text("\(Int((clamped * 100).rounded()))%")
                    .font(.system(size: max(11, diameter * 0.29), weight: .bold)).monospacedDigit()
                    .foregroundStyle(Brand.text)
                    .minimumScaleFactor(0.7).lineLimit(1)
                    .padding(.horizontal, lineWidth + 2)
            }
        }
        .padding(lineWidth / 2)
        .frame(width: diameter, height: diameter)
        .animation(Brand.Motion.progress, value: clamped)
        .accessibilityElement(children: .ignore)
        .accessibilityValue("\(Int((clamped * 100).rounded())) percent")
    }
}

/// A flat progress bar with its percentage after it. `value` is 0...1.
struct ProgressBar: View {
    let value: Double
    var showsPercent = true
    var tint: Color = Brand.accent

    var body: some View {
        let clamped = min(1, max(0, value))
        HStack(spacing: 14) {
            Capsule(style: .circular).fill(Brand.track)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule(style: .circular).fill(tint)
                            .frame(width: max(clamped > 0 ? Brand.Metric.bar : 0, proxy.size.width * clamped))
                    }
                }
                .frame(height: Brand.Metric.bar)
            if showsPercent {
                Text("\(Int((clamped * 100).rounded()))%").brandText(.bodyStrong).fontWeight(.bold).monospacedDigit()
                    .foregroundStyle(Brand.text)
            }
        }
        .animation(Brand.Motion.progress, value: clamped)
        .accessibilityElement(children: .ignore)
        .accessibilityValue("\(Int((clamped * 100).rounded())) percent")
    }
}

// MARK: Goal rows

/// Where a goal stands today, as the trailing mark of its row shows it.
enum GoalState: Equatable {
    /// Nothing yet: an empty circle.
    case empty
    /// Part of the way, 0...1: a ring with its percentage.
    case progress(Double)
    /// Done: a filled accent circle with a check.
    case done
    /// The day closed without it: a red ring with a cross.
    case missed
}

/// The trailing mark of a goal row: empty circle, ring with percent, filled check, or missed.
struct GoalStateMark: View {
    let state: GoalState
    var size: CGFloat = Brand.Metric.stateMark

    var body: some View {
        Group {
            switch state {
            case .empty:
                Circle().strokeBorder(Brand.outline, lineWidth: 2).frame(width: size, height: size)
            case .progress(let value):
                // The ring is larger than the other marks so its percentage stays readable.
                ProgressRing(value: value, diameter: size * 1.4, lineWidth: size * 0.14, showsPercent: true)
            case .done:
                Circle().fill(Brand.accent).frame(width: size, height: size)
                    .overlay {
                        Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .heavy))
                            .foregroundStyle(Brand.onAccent)
                    }
            case .missed:
                Circle().strokeBorder(Brand.detail, lineWidth: 2).frame(width: size, height: size)
                    .overlay {
                        Image(systemName: "xmark").font(.system(size: size * 0.42, weight: .heavy))
                            .foregroundStyle(Brand.detail)
                    }
            }
        }
        .frame(width: size * 1.4, height: size * 1.4)
        .accessibilityHidden(true)
    }
}

/// One goal as a row: pictogram, name, an optional detail under it, and its state at the trailing
/// edge. Rows stack with a `SectionSeparator` between them; the caller makes the row a button
/// and gives it its accessibility label.
struct GoalRow: View {
    let pictogram: GoalPictogram
    let name: String
    var detail: String?
    let state: GoalState
    /// The pictogram's colour: the accent for water, the text colour otherwise.
    var tint: Color?
    var minimumHeight = Brand.Metric.row
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title3) private var pictogramBox = 36.0

    var body: some View {
        HStack(spacing: typeSize.isAccessibilitySize ? 8 : 16) {
            PictogramView(pictogram)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(tint ?? (pictogram == .drop ? Brand.accent : Brand.text))
                .frame(width: min(48, pictogramBox))
            VStack(alignment: .leading, spacing: 2) {
                Text(name).brandText(.headline).foregroundStyle(Brand.text).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                if let detail {
                    Text(detail).brandText(.footnote).foregroundStyle(Brand.textSecondary).lineLimit(2)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            GoalStateMark(state: state)
        }
        .frame(minHeight: minimumHeight)
        .contentShape(Rectangle())
    }
}

/// A goal as a ring with its pictogram inside and its name under it: Today's row of five and the
/// widgets' requirements. Every state has a glyph as well as a colour: a dash while pending, a
/// percentage in progress, a check when done, a cross on a red dashed ring when missed.
struct RingGauge: View {
    enum State: Equatable { case pending, progress(Double), done, missed }

    let pictogram: GoalPictogram
    let label: String
    let state: State
    var showsPercent = false
    var labelFont: Font = Brand.Font.label
    /// Widgets have no `onChange` pop: they draw the done stroke themselves (`WidgetRingFill`)
    /// and the check scales in as WidgetKit animates the new entry (Reduce Motion fades).
    var fillsDone = false
    /// A width the label shrinks, then truncates, to: for names the person chose. Nil keeps
    /// the label at its natural width.
    var labelWidth: CGFloat? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @SwiftUI.State private var pop = false

    static let diameter: CGFloat = 64
    static let stroke: CGFloat = 6

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(Brand.track, lineWidth: Self.stroke)
                    .opacity(state == .missed ? 0 : 1)
                switch state {
                case .missed:
                    Circle().stroke(Brand.detail, style: StrokeStyle(lineWidth: Self.stroke, lineCap: .round, dash: [3, 6]))
                case .done where !fillsDone:
                    Circle().stroke(Brand.accent, lineWidth: Self.stroke)
                case .progress(let value):
                    Circle().trim(from: 0, to: max(0.001, min(1, value)))
                        .stroke(Brand.accent, style: StrokeStyle(lineWidth: Self.stroke, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                case .pending, .done:
                    EmptyView()
                }
                VStack(spacing: 2) {
                    PictogramView(pictogram, size: 22).foregroundStyle(iconColor)
                    glyph
                }
            }
            .padding(Self.stroke / 2)
            .frame(width: Self.diameter, height: Self.diameter)
            .scaleEffect(pop ? 1.06 : 1)
            .animation(reduceMotion ? (fillsDone ? Brand.Motion.quick : nil) : Brand.Motion.progress, value: state)
            if let labelWidth {
                // Natural size whenever it fits, so a short name matches the others.
                ViewThatFits(in: .horizontal) {
                    name.lineLimit(1).fixedSize()
                    name.lineLimit(1).minimumScaleFactor(0.7).truncationMode(.tail)
                }
                .frame(maxWidth: labelWidth)
            } else {
                name.lineLimit(1).fixedSize()
            }
        }
        .onChange(of: state) { old, new in
            guard new == .done, old != .done, !reduceMotion else { return }
            withAnimation(.spring(response: 0.25, dampingFraction: 0.5)) { pop = true }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(220))
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { pop = false }
            }
        }
    }

    private var name: some View {
        Text(label).font(labelFont).foregroundStyle(labelColor)
    }

    @ViewBuilder private var glyph: some View {
        switch state {
        case .done:
            Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(Brand.accent)
                .transition(fillsDone && !reduceMotion ? .scale(scale: 0.3).combined(with: .opacity) : .opacity)
        case .missed:
            Image(systemName: "xmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(Brand.detail)
        case .progress(let value) where showsPercent:
            Text("\(Int((min(1, value) * 100).rounded()))%").font(.system(size: 11, weight: .bold)).monospacedDigit()
                .foregroundStyle(Brand.text)
        case .pending where showsPercent:
            Text("0%").font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(Brand.textSecondary)
        default:
            Capsule(style: .circular).fill(Brand.outline).frame(width: 12, height: 3)
        }
    }

    private var iconColor: Color {
        switch state {
        case .pending: Brand.outline
        case .missed: Brand.detail
        case .done, .progress: pictogram == .drop ? Brand.accent : Brand.text
        }
    }

    private var labelColor: Color {
        switch state {
        case .pending: Brand.textSecondary
        case .missed: Brand.danger
        case .done, .progress: Brand.text
        }
    }
}

// MARK: Fields

extension View {
    /// The brand's text field: a flat `surface` capsule, with an accent outline while focused.
    /// Apply to a `TextField` or `SecureField` (or the row that holds one).
    func brandField(focused: Bool, height: CGFloat = Brand.Metric.field) -> some View {
        self
            .frame(minHeight: max(height, Brand.Metric.field))
            .background(Capsule(style: .circular).fill(Brand.surface))
            .overlay {
                if focused { Capsule(style: .circular).strokeBorder(Brand.accent, lineWidth: 2) }
            }
            .contentShape(Capsule(style: .circular))
    }
}

// MARK: Segmented control

/// A flat segmented control: a `surface` track whose selected segment is filled with the accent.
struct BrandSegmented<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    @ScaledMetric(relativeTo: .subheadline) private var height = 44.0

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let selected = option.value == selection
                Button { selection = option.value } label: {
                    Text(option.label).brandText(.bodyStrong)
                        .foregroundStyle(selected ? Brand.onAccent : Brand.text)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity).frame(minHeight: height - 8)
                        .background { if selected { Capsule(style: .circular).fill(Brand.accent) } }
                        .contentShape(Capsule(style: .circular))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule(style: .circular).fill(Brand.surface))
        .animation(Brand.Motion.quick, value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}
