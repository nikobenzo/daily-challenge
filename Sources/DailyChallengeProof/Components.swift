import AppKit
import SwiftUI

// MARK: The slab

/// The solid panel every screen stands on: the ground's colour on a lip of its own that
/// shows `Theme.Size.slabLip` below it. Opaque, so no desktop shows through and nothing
/// depends on a system material. Its 2 pt edge is drawn over the content (`SlabEdge`).
struct SlabBackground: View {
    var cornerRadius: CGFloat = Theme.Size.sheetRadius
    var lip: CGFloat = Theme.Size.slabLip
    @Environment(\.appColor) private var appColor
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let dark = scheme == .dark
        ZStack {
            shape.fill(appColor?.lip(dark: dark) ?? Theme.slabLip).offset(y: lip)
            shape.fill(appColor?.surface(dark: dark) ?? Theme.ground)
        }
        .background(SlabMarker())
        .accessibilityHidden(true)
    }
}

/// The slab's 2 pt edge, over whatever stands on it, so a scene that fills the slab keeps
/// it. Increase Contrast strengthens it.
struct SlabEdge: View {
    var cornerRadius: CGFloat = Theme.Size.sheetRadius
    @Environment(\.appColor) private var appColor
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(contrast == .increased ? Theme.textPrimary.opacity(0.7) : appColor?.edge(dark: scheme == .dark) ?? Theme.separator,
                          lineWidth: Theme.Size.rule)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Marks the slab's frame for the popup panel (hit-testing the slab, the developer probe).
struct SlabMarker: NSViewRepresentable {
    func makeNSView(context: Context) -> SlabMarkerView { SlabMarkerView() }
    func updateNSView(_ view: SlabMarkerView, context: Context) {}
}

final class SlabMarkerView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

extension View {
    /// Stands the view on the slab and clips it to the slab's corners.
    func slab(cornerRadius: CGFloat = Theme.Size.sheetRadius) -> some View {
        clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .background(SlabBackground(cornerRadius: cornerRadius))
            .overlay(SlabEdge(cornerRadius: cornerRadius))
    }
}

/// The slab's one soft shadow (CSS `0 y blur`), drawn only outside the shape. It is a
/// pre-rendered image stretched along the shape's straight sides rather than a Core Animation
/// shadow: cacheDisplay (renders and popup captures) draws CA shadow offsets upside down, an
/// image looks the same everywhere, and an animating height costs no blur per frame. Tinted
/// with a dynamic colour token.
struct OuterShadow: View {
    let cornerRadius: CGFloat
    var style: RoundedCornerStyle = .continuous
    let color: Color
    let blur: CGFloat
    let y: CGFloat

    var body: some View {
        GeometryReader { proxy in
            // Enough straight side above and below the stretched row that the blur of the
            // corners never reaches it; a shorter shape is drawn exactly.
            let core = min(proxy.size.height, 2 * (cornerRadius + blur + y))
            let image = Self.image(width: proxy.size.width, height: core, cornerRadius: cornerRadius,
                                   style: style, blur: blur, y: y)
            let top = (blur + core / 2).rounded(.down)
            let leading = ((image.size.width - 1) / 2).rounded(.down)
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable(capInsets: EdgeInsets(top: top, leading: leading, bottom: image.size.height - top - 1,
                                                 trailing: image.size.width - leading - 1), resizingMode: .stretch)
                .foregroundStyle(color)
                .frame(width: proxy.size.width + 2 * blur, height: proxy.size.height + 2 * blur + y)
                .offset(x: -blur, y: -blur)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private struct Key: Hashable {
        let width: CGFloat, height: CGFloat, cornerRadius: CGFloat, continuous: Bool, blur: CGFloat, y: CGFloat
    }
    @MainActor private static var cache: [Key: NSImage] = [:]

    /// The shadow of a black shape, with the shape itself cut out, at 2x.
    @MainActor static func image(width: CGFloat, height: CGFloat, cornerRadius: CGFloat, style: RoundedCornerStyle,
                                 blur: CGFloat, y: CGFloat) -> NSImage {
        let key = Key(width: width, height: height, cornerRadius: cornerRadius, continuous: style == .continuous, blur: blur, y: y)
        if let image = cache[key] { return image }
        let scale: CGFloat = 2
        let size = CGSize(width: width + 2 * blur, height: height + 2 * blur + y)
        guard size.width > 0, size.height > 0, let context = CGContext(
            data: nil, width: Int((size.width * scale).rounded(.up)), height: Int((size.height * scale).rounded(.up)),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return NSImage(size: .zero) }
        // Top-left origin in points; CG shadow geometry stays in pixels with y up.
        context.translateBy(x: 0, y: CGFloat(context.height))
        context.scaleBy(x: scale, y: -scale)
        let path = RoundedRectangle(cornerRadius: min(cornerRadius, height / 2), style: style)
            .path(in: CGRect(x: blur, y: blur, width: width, height: height)).cgPath
        let black = CGColor(gray: 0, alpha: 1)
        context.setShadow(offset: CGSize(width: 0, height: -y * scale), blur: blur * scale, color: black)
        context.setFillColor(black)
        context.addPath(path)
        context.fillPath()
        context.setShadow(offset: .zero, blur: 0, color: nil)
        context.setBlendMode(.clear)
        context.addPath(path)
        context.fillPath()
        let image = context.makeImage().map { NSImage(cgImage: $0, size: size) } ?? NSImage(size: .zero)
        cache[key] = image
        return image
    }
}

// MARK: Brand pictures

/// The brand's pictures: the jug mark and the nine badges. scripts/build-proof.sh copies
/// them into the app's `Resources/Art` from the iPhone's asset catalogue, so the Mac never
/// keeps a second copy. A missing picture is nil, never a crash: callers draw a stand-in.
@MainActor
enum BrandArt {
    private static var cache: [String: NSImage?] = [:]

    /// `name` is the catalogue's: "BrandMark", "Badge14". `dark` picks a picture's dark twin
    /// where it has one.
    static func image(_ name: String, dark: Bool = false) -> NSImage? {
        let key = dark ? name + "-dark" : name
        if let cached = cache[key] { return cached }
        let image = url(key).flatMap(NSImage.init(contentsOf:)) ?? (dark ? Self.image(name) : nil)
        cache[key] = image
        return image
    }

    static func url(_ file: String) -> URL? {
        let manager = FileManager.default
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("Art/\(file).png"),
           manager.fileExists(atPath: bundled.path) { return bundled }
        #if DEBUG
        // `swift test` and `swift run` have no bundle: read the catalogue in the source tree.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let dark = file.hasSuffix("-dark")
        let name = dark ? String(file.dropLast(5)) : file
        let set = root.appendingPathComponent("iOS/Shared/Brand.xcassets/\(name).imageset")
        let candidates = name == "BrandMark" ? ["mark@2x.png"] : ["\(name)\(dark ? "-dark" : "")@3x.png"]
        for candidate in candidates where manager.fileExists(atPath: set.appendingPathComponent(candidate).path) {
            return set.appendingPathComponent(candidate)
        }
        #endif
        return nil
    }
}

/// A brand picture at a size, or nothing where it is missing.
struct BrandPicture: View {
    let name: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let image = BrandArt.image(name, dark: scheme == .dark) {
            Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                .accessibilityHidden(true)
        }
    }
}

/// The app's mark: the walking jug, or a drop on an accent tile where the picture is missing.
struct AppMark: View {
    var size: CGFloat = 28

    var body: some View {
        Group {
            if let image = BrandArt.image("BrandMark") {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            } else {
                RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).fill(Theme.accent)
                    .overlay { Image(systemName: "drop.fill").font(.system(size: size * 0.45, weight: .bold)).foregroundStyle(Theme.onAccent) }
            }
        }
        .frame(width: size * 1.09, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: Switch, choices and stepper

/// A switch as a toy: a flat track that flips colour in one frame and a round knob on its
/// own lip that is thrown across. Same accessibility as a native switch.
struct ToyToggleStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.trackerReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        let size = Theme.Size.toggle, knob = Theme.Size.toggleKnob
        let travel = (size.width - knob) / 2 - 4
        HStack {
            configuration.label
            Spacer(minLength: 8)
            Button { configuration.isOn.toggle() } label: {
                Capsule(style: .circular).fill(on ? Theme.accent : Theme.grey)
                    .overlay(Capsule(style: .circular).strokeBorder(on ? Theme.accentLip : Theme.greyLip, lineWidth: Theme.Size.rule))
                    .transaction(value: on) { $0.animation = nil }
                    .frame(width: size.width, height: size.height)
                    .overlay {
                        Ellipse().fill(Color(nsColor: Theme.Palette.pearl))
                            .frame(width: knob, height: knob - 3)
                            .padding(.bottom, 3)
                            .background(StopShape(lip: 3).fill(on ? Theme.accentLip : Theme.line))
                            .offset(x: on ? travel : -travel)
                            .animation((reduceMotionOverride ?? systemReduceMotion) ? nil : Theme.Motion.fly, value: on)
                    }
                    .contentShape(Capsule(style: .circular))
            }
            .buttonStyle(.plain)
            .opacity(isEnabled ? 1 : 0.45)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityAction { configuration.isOn.toggle() }
    }
}

/// A few choices as a row of small keys, each an SF Symbol (or short text) with a tooltip
/// and an accessibility label. The chosen key wears the pale accent in an accent edge; the
/// change flips in one frame.
struct IconSegmented<Value: Hashable>: View {
    struct Option {
        let value: Value
        var symbol: String?
        var text: String?
        let label: String
    }

    @Binding var selection: Value
    let options: [Option]
    var cell: CGSize = Theme.Size.segmentCell

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.value) { option in
                let selected = option.value == selection
                Button { selection = option.value } label: {
                    glyph(option).frame(width: cell.width - 22)
                }
                .buttonStyle(KeyStyle.choice(selected, height: cell.height + 3))
                .help(option.label)
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
            }
        }
    }

    @ViewBuilder private func glyph(_ option: Option) -> some View {
        if let symbol = option.symbol {
            Image(systemName: symbol).font(.system(size: 14, weight: .bold))
        } else {
            Text(option.text ?? "").font(.system(size: 13, weight: .heavy))
        }
    }
}

/// "−  90 min  +": two small round keys round a value.
struct PillStepper: View {
    let text: String
    let accessibilityText: String
    let decrement: (() -> Void)?
    let increment: (() -> Void)?

    var body: some View {
        HStack(spacing: 6) {
            step("minus", action: decrement, label: "Decrease")
            Text(text).font(Theme.Fonts.pill).monospacedDigit().foregroundStyle(Theme.textPrimary)
                .frame(minWidth: 52)
            step("plus", action: increment, label: "Increase")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityValue(text)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: increment?()
            case .decrement: decrement?()
            @unknown default: break
            }
        }
    }

    private func step(_ symbol: String, action: (() -> Void)?, label: String) -> some View {
        Button { action?() } label: { Image(systemName: symbol) }
            .buttonStyle(RoundKeyStyle(size: 30))
            .disabled(action == nil)
            .help(label)
    }
}

// MARK: Fields

/// A 46 pt field with a leading icon: a light face in a 2 pt edge that turns accent with the
/// focus and red with an error, a tick when valid, and an eye button that reveals a password.
struct InputField<Focus: Hashable>: View {
    let symbol: String
    let placeholder: String
    @Binding var text: String
    var secure = false
    var invalid = false
    var valid = false
    var monospaced = false
    var contentType: NSTextContentType?
    let focus: FocusState<Focus?>.Binding
    let equals: Focus
    var onSubmit: () -> Void = {}
    @State private var reveal = false

    var body: some View {
        let focused = focus.wrappedValue == equals
        let shape = RoundedRectangle(cornerRadius: Theme.Size.keyRadius, style: .continuous)
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(invalid ? Theme.danger : focused ? Theme.accent : Theme.textSecondary)
                .frame(width: 18)
                .accessibilityHidden(true)
            Group {
                if secure && !reveal {
                    SecureField(placeholder, text: $text, prompt: prompt)
                } else {
                    TextField(placeholder, text: $text, prompt: prompt)
                }
            }
            .textFieldStyle(.plain)
            .font(monospaced ? .system(size: 18, weight: .bold, design: .rounded).monospacedDigit() : Theme.Fonts.field)
            .tracking(monospaced ? 2 : 0)
            .foregroundStyle(Theme.textPrimary)
            .textContentType(contentType)
            .focused(focus, equals: equals)
            .onSubmit(onSubmit)
            if invalid {
                Image(systemName: "exclamationmark.circle").foregroundStyle(Theme.danger).accessibilityHidden(true)
            } else if valid {
                Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy)).foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
            } else if secure {
                Button { reveal.toggle() } label: {
                    Image(systemName: reveal ? "eye.slash" : "eye").foregroundStyle(Theme.textSecondary)
                }
                .buttonStyle(.plain)
                .help(reveal ? "Hide password" : "Show password")
                .accessibilityLabel(reveal ? "Hide password" : "Show password")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: Theme.Size.field)
        .background(shape.fill(invalid ? Theme.dangerTint : Theme.fieldFill))
        .overlay { shape.strokeBorder(invalid ? Theme.danger : focused ? Theme.accent : Theme.line, lineWidth: Theme.Size.rule) }
        .contentShape(shape)
    }

    private var prompt: Text { Text(placeholder).foregroundStyle(Theme.textTertiary) }
}
