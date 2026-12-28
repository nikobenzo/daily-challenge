import SwiftUI

/// The walking jug, cut out of the approved icon study with a transparent background
/// (`BrandMark` in Brand.xcassets; made by iOS/scripts/brand/make-brand-assets.swift).
/// Sized by its height; it is 1.095 times as wide.
struct BrandMark: View {
    var height: CGFloat = 44
    /// The soft floor shadow the jug stands on. The only shadow in the brand.
    var shadow = false

    /// Width over height of the cut-out.
    static let aspect: CGFloat = 240.0 / 219.0

    var body: some View {
        Image("BrandMark")
            .resizable().interpolation(.high).scaledToFit()
            .frame(width: height * Self.aspect, height: height)
            .background(alignment: .bottom) {
                if shadow {
                    Ellipse().fill(Brand.Palette.cobalt.opacity(0.22))
                        .frame(width: height * 0.9, height: height * 0.07)
                        .blur(radius: height * 0.045)
                        .offset(y: height * 0.02)
                }
            }
            .accessibilityHidden(true)
    }
}

/// "Daily Challenge" in live bold system type with the small Cobalt drop that stands in for the
/// dot of the "i". One line or two; read by VoiceOver as one name.
struct BrandWordmark: View {
    enum Layout { case stacked, inline }

    var layout = Layout.stacked
    /// The type's size in points. It does not follow Dynamic Type: the lockup is a picture of the
    /// name, and the name is always spoken in full.
    var size: CGFloat = 34
    var color: Color = Brand.text

    var body: some View {
        Group {
            switch layout {
            case .stacked:
                // Two lines set tight, as in the logo study (a little looser, so the "y" clears the "l").
                VStack(alignment: .leading, spacing: -size * 0.3) {
                    daily
                    word("Challenge")
                }
            case .inline:
                HStack(alignment: .firstTextBaseline, spacing: size * 0.24) {
                    daily
                    word("Challenge")
                }
            }
        }
        .foregroundStyle(color)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Daily Challenge")
        .accessibilityAddTraits(.isHeader)
    }

    /// "Da", a dotless "ı" carrying the drop, then "ly".
    private var daily: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            word("Da")
            word("\u{0131}")
                .overlay(alignment: .top) {
                    Image(systemName: "drop.fill")
                        .font(.system(size: size * 0.27, weight: .black))
                        .foregroundStyle(Brand.accent)
                        // From the top of the line box down to where the dot of an "i" sits.
                        .offset(x: -size * 0.012, y: size * 0.165)
                }
            word("ly")
        }
    }

    private func word(_ text: String) -> some View {
        Text(text).font(.system(size: size, weight: .bold)).tracking(-size * 0.03).lineLimit(1)
    }
}

/// The logo: the jug mark beside the wordmark. `stacked` is the full lockup (sign-in, welcome);
/// `inline` is the one-line version for a screen's header.
struct BrandLogo: View {
    var layout = BrandWordmark.Layout.stacked
    /// The wordmark's type size; the mark is sized from it.
    var size: CGFloat = 34

    var body: some View {
        HStack(alignment: .center, spacing: layout == .stacked ? size * 0.32 : size * 0.36) {
            BrandMark(height: layout == .stacked ? size * 2.5 : size * 1.5, shadow: layout == .stacked)
            BrandWordmark(layout: layout, size: size)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Daily Challenge")
        .accessibilityAddTraits(.isHeader)
    }
}
