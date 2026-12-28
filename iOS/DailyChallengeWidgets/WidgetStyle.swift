import SwiftUI
import UIKit
import WidgetKit

// The widgets' share of the brand (docs/brand.md, docs/ios-widgets-look.md): the colours for
// each way the system draws a widget, a compact type scale, and the small pieces the three
// widgets share (the goal marks, the pour pill, the round minus).

// MARK: Rendering modes

/// How the system is drawing the widget.
enum WidgetLook: Equatable, Sendable {
    /// The Home Screen in Light or Dark: the brand's own colours on the brand's ground.
    case fullColor
    /// A tinted or clear Home Screen: the system keeps only each shape's opacity and draws it in
    /// white or, where it is marked accentable, in the tint.
    case accented
    /// The Lock Screen and StandBy at night: one colour, brighter where the drawing is whiter.
    case vibrant

    init(_ mode: WidgetRenderingMode) {
        if mode == .accented { self = .accented }
        else if mode == .vibrant { self = .vibrant }
        else { self = .fullColor }
    }
}

extension EnvironmentValues {
    /// In-process renders cannot set WidgetKit's rendering mode; they set this instead.
    @Entry var widgetLookOverride: WidgetLook? = nil
}

/// The colours of the mode the widget is drawn in. In colour they are the brand's roles. Where
/// the system flattens colour, hierarchy is carried by opacity alone: full for text and data,
/// less for supporting text, a wash for tracks and quiet fills.
struct WidgetInk {
    let look: WidgetLook
    private var mono: Bool { look != .fullColor }

    var text: Color { mono ? .white : Brand.text }
    var textSecondary: Color { mono ? .white.opacity(0.68) : Brand.textSecondary }
    /// Empty circles and other quiet glyphs.
    var outline: Color { mono ? .white.opacity(0.6) : Brand.outline }
    /// The unfilled part of a ring.
    var track: Color { mono ? .white.opacity(0.26) : Brand.track }
    /// The round minus and the quiet pill.
    var surface: Color { mono ? .white.opacity(0.16) : Brand.surface }
    /// Water, progress, checks and the pour pill. Mark the view accentable as well.
    var accent: Color { mono ? .white : Brand.accent }
    /// The pour pill's fill: solid in colour, a wash under full-strength text otherwise.
    var pill: Color { mono ? .white.opacity(0.3) : Brand.accent }
    var onPill: Color { mono ? .white : Brand.onAccent }
    /// The flame and a missed goal's ring.
    var detail: Color { mono ? .white : Brand.detail }
    /// Red text: "Late".
    var danger: Color { mono ? .white : Brand.danger }
}

/// Reads the ink for the current rendering mode: `@WidgetInked private var ink`.
@propertyWrapper struct WidgetInked: DynamicProperty {
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.widgetLookOverride) private var override
    var wrappedValue: WidgetInk { WidgetInk(look: override ?? WidgetLook(mode)) }
}

// MARK: Motion

// No clocks or loops in the extension. After a tap the intent's timeline reload replaces the
// entry, and WidgetKit animates the difference with the animations below: the jug's still
// dissolves into the next level, totals roll, checks fade in over their circles. Reduce Motion
// swaps each for a short dissolve.
enum WidgetMotion {
    /// The level change: cubic ease-out, as the app's pour settles.
    static let fill = Animation.timingCurve(0.33, 1, 0.68, 1, duration: 0.66)
    /// The extras tick.
    static let tick = Animation.spring(response: 0.3, dampingFraction: 0.6)
    static let dissolve = Brand.Motion.quick
}

// MARK: Type

/// The widgets' compact scale of the brand's type: Apple's system face, heavy numbers with
/// tabular figures, bold names. A widget is far smaller than a screen, so its sizes are below the
/// app's (`Brand.TextStyle`); every one still grows with the widget's Dynamic Type size, up to the
/// limit its row sets.
enum WidgetType {
    /// 34 heavy: the medium water total.
    case number
    /// 18 heavy: its unit, on the same baseline.
    case unit
    /// 27 heavy: the small water total.
    case smallNumber
    /// 15 heavy: its unit.
    case smallUnit
    /// 24 heavy: "Day 12".
    case title
    /// 15 bold: the streak, a widget's own heading, pill labels.
    case headline
    /// 13 bold: a goal's name under its pictogram.
    case label
    /// 11 bold: a long goal name on two lines.
    case smallLabel
    /// 15 medium: an extras row.
    case body
    /// 13 medium: a supporting line.
    case caption
    /// 11 medium: the challenge date.
    case small

    var size: CGFloat {
        switch self {
        case .number: 34
        case .smallNumber: 27
        case .title: 24
        case .unit: 18
        case .smallUnit, .headline, .body: 15
        case .label, .caption: 13
        case .smallLabel, .small: 11
        }
    }

    var weight: Font.Weight {
        switch self {
        case .number, .unit, .smallNumber, .smallUnit, .title: .heavy
        case .headline, .label, .smallLabel: .bold
        case .body, .caption, .small: .medium
        }
    }

    var relativeTo: Font.TextStyle {
        switch self {
        case .number, .smallNumber, .title: .title
        case .unit, .smallUnit, .headline, .body: .subheadline
        case .label, .caption: .footnote
        case .smallLabel, .small: .caption2
        }
    }

    /// Tight on the heavy sizes, as in the brand.
    var tracking: CGFloat {
        switch self {
        case .number: -1.0
        case .smallNumber: -0.8
        case .title: -0.6
        case .unit, .smallUnit: -0.2
        default: 0
        }
    }
}

private struct WidgetTextModifier: ViewModifier {
    let style: WidgetType
    @ScaledMetric private var size: CGFloat

    init(style: WidgetType) {
        self.style = style
        _size = ScaledMetric(wrappedValue: style.size, relativeTo: style.relativeTo)
    }

    func body(content: Content) -> some View {
        // `.weight(_:)` on the font, not `system(size:weight:)`: SpringBoard drew a weight passed
        // with a text style and design as regular on placed widgets (iOS 27 simulator).
        content.font(.system(size: size).weight(style.weight)).tracking(style.tracking * size / style.size)
    }
}

extension View {
    /// A widget text style at the widget's Dynamic Type size (and under any `dynamicTypeSize`
    /// limit above it).
    func widgetText(_ style: WidgetType) -> some View { modifier(WidgetTextModifier(style: style)) }
}

// MARK: Marks

/// Where a goal stands, as the mark under its name shows it.
enum WidgetGoalState: Equatable {
    /// Nothing yet: an empty circle.
    case pending
    /// Part of the way: a ring with its percentage (water only).
    case progress(percent: Int)
    /// Done: a filled accent circle with a check.
    case done
    /// The day's diet marked missed: a red ring with a cross.
    case missed
}

/// The mark of a goal: empty circle, ring with percent, filled check, or missed. Every state has
/// a shape of its own, so it reads without colour.
///
/// The filled check is always in the tree and always accentable; only its opacity changes with
/// the entry. A view whose accentable flag flips between entries is swapped by WidgetKit in one
/// frame (docs/ios-widgets-animations-evidence.md).
struct WidgetGoalMark: View {
    let state: WidgetGoalState
    /// The diameter of the check and the empty circle; the ring is a quarter larger, so its
    /// percentage stays readable.
    var size: CGFloat = 32
    @WidgetInked private var ink
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let done = state == .done
        ZStack {
            Circle().strokeBorder(ink.outline, lineWidth: max(1.5, size / 16))
                .frame(width: size, height: size)
                .opacity(state == .pending ? 1 : 0)
            if case .progress(let percent) = state {
                WidgetPercentRing(percent: percent, diameter: size * 1.25)
            }
            if state == .missed {
                Circle().strokeBorder(ink.detail, lineWidth: max(1.5, size / 16))
                    .frame(width: size, height: size)
                    .overlay {
                        Image(systemName: "xmark").font(.system(size: size * 0.42).weight(.heavy))
                            .foregroundStyle(ink.detail)
                    }
            }
            WidgetCheck(size: size)
                .opacity(done ? 1 : 0)
                .scaleEffect(done || reduceMotion ? 1 : 0.6)
        }
        .frame(width: size * 1.25, height: size * 1.25)
        .animation(reduceMotion ? WidgetMotion.dissolve : WidgetMotion.fill, value: state)
        .accessibilityHidden(true)
    }
}

/// A filled accent circle with a check. In colour the check is the "on accent" tone; where the
/// system keeps only opacity the check is a hole in the circle, so it shows on any ground.
struct WidgetCheck: View {
    var size: CGFloat = 32
    @WidgetInked private var ink

    var body: some View {
        Group {
            if ink.look == .fullColor {
                Image(systemName: "checkmark.circle.fill").resizable()
                    .symbolRenderingMode(.palette).foregroundStyle(Brand.onAccent, Brand.accent)
            } else {
                Image(systemName: "checkmark.circle.fill").resizable()
                    .symbolRenderingMode(.monochrome).foregroundStyle(ink.accent)
            }
        }
        .fontWeight(.bold)
        .scaledToFit()
        .frame(width: size, height: size)
        .widgetAccentable()
    }
}

/// A ring that fills clockwise from the top with its percentage in the middle.
struct WidgetPercentRing: View {
    let percent: Int
    var diameter: CGFloat = 40
    @WidgetInked private var ink

    var body: some View {
        let lineWidth = max(3.5, diameter * 0.115)
        let value = Double(min(100, max(0, percent))) / 100
        ZStack {
            Circle().stroke(ink.track, lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0.001, value))
                .stroke(ink.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(value > 0 ? 1 : 0)
                .widgetAccentable()
            Text("\(percent)%")
                .font(.system(size: diameter * 0.29).weight(.bold)).monospacedDigit()
                .foregroundStyle(ink.text)
                .lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, lineWidth + 1.5)
        }
        .padding(lineWidth / 2)
        .frame(width: diameter, height: diameter)
    }
}

// MARK: Water controls

/// Clear and Tinted turn a translucent SwiftUI fill white, which washes out the white
/// label over a pale wallpaper. Keep the Ink backing in colour just like the jug still.
/// The label remains live text and the widget's glass stays visible around the controls.
struct WidgetControlBackground: View {
    var quiet = false
    @WidgetInked private var ink

    private static let backing: UIImage = {
        let size = CGSize(width: 1, height: 1)
        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor(Brand.Palette.ink).setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }()

    var body: some View {
        if ink.look == .accented {
            Image(uiImage: Self.backing).resizable()
                .widgetAccentedRenderingMode(.fullColor)
                .opacity(quiet ? 0.68 : 0.82)
                .clipShape(Capsule(style: .circular))
        } else {
            Capsule(style: .circular).fill(quiet ? ink.surface : ink.pill)
                .widgetAccentable(!quiet)
        }
    }
}

/// + the day's glass size (450 ml unless changed): the filled accent pill until the goal is met,
/// then the quiet one (as in Today).
struct WidgetPourPill: View {
    let height: CGFloat
    let quiet: Bool
    var glass = 450
    @WidgetInked private var ink

    var body: some View {
        // Scale the whole label together so a 1,000 ml glass still fits the small pill.
        Text("+ \(glass.formatted()) ml")
            .widgetText(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .foregroundStyle(quiet ? ink.text : ink.onPill)
            .padding(.horizontal, 5)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .background { WidgetControlBackground(quiet: quiet) }
            .contentShape(Capsule(style: .circular))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Add \(glass.formatted()) ml")
    }
}

/// The round minus that undoes today's latest pour. Faded while there is none to undo.
struct WidgetUndoButton: View {
    let size: CGFloat
    let enabled: Bool
    @WidgetInked private var ink

    var body: some View {
        Image(systemName: "minus")
            .font(.system(size: size * 0.4).weight(.bold))
            .foregroundStyle(ink.text)
            .frame(width: size, height: size)
            .background { WidgetControlBackground(quiet: true) }
            .opacity(enabled ? 1 : 0.4)
            .contentShape(Circle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(enabled ? "Undo latest pour" : "Undo latest pour, no pour today")
    }
}
