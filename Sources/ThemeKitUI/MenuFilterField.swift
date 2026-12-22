// ThemeKitUI — the filter box `ThemedMenu` draws above its rows when
// `filtersByTyping` is on. It only shows the text: the menu's keyDown monitor edits
// it, because the menu's panel is never key and so has no field editor to offer.

import SwiftUI
import AppKit
import Palette
import PaletteKit
import ThemeKit          // phosphorImage

struct MenuFilterField: View {
    let text: String
    let placeholder: String
    let density: Density
    let palette: ResolvedPalette

    // The menu measures with these before SwiftUI lays out, so `body` uses no others.
    private static let iconPt: CGFloat = 14
    private static let iconGap = CGFloat(Space.sm)
    private static let sidePad = CGFloat(Space.md)       // inside the box
    private static let margin = CGFloat(Space.sm)        // around the box
    private static let topPad = CGFloat(Space.xxs)       // on top of the menu's own
    private static let hairline: CGFloat = 1
    private static let belowHairline = CGFloat(Space.xs)

    private var boxHeight: CGFloat { ListMetrics.forDensity(density).singleRow }

    var bandHeight: CGFloat {
        Self.topPad + boxHeight + Self.margin + Self.hairline + Self.belowHairline
    }

    /// The width that shows the placeholder whole.
    var fittingWidth: CGFloat {
        let label = ceil((placeholder as NSString).size(withAttributes: [.font: palette.uiFont(.body)]).width)
        return 2 * (Self.margin + Self.sidePad) + Self.iconPt + Self.iconGap + label
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Self.iconGap) {
                if let icon = phosphorImage("magnifying-glass", pt: Self.iconPt) {
                    Image(nsImage: icon).renderingMode(.template)
                        .foregroundStyle(Color(nsColor: palette.muted))
                }
                HStack(spacing: 1) {
                    Text(text.isEmpty ? placeholder : text)
                        .foregroundStyle(Color(nsColor: text.isEmpty ? palette.muted : palette.foreground))
                        .lineLimit(1)
                        .truncationMode(.head)           // the end being typed stays visible
                    if !text.isEmpty {
                        Rectangle().fill(Color(nsColor: palette.primary))
                            .frame(width: 1.5, height: Self.iconPt)
                    }
                }
                Spacer(minLength: 0)
            }
            .font(Font(palette.uiFont(.body) as CTFont))
            .padding(.horizontal, Self.sidePad)
            .frame(height: boxHeight)
            .overlay(RoundedRectangle(cornerRadius: CGFloat(Radius.sm))
                .strokeBorder(Color(nsColor: palette.border), lineWidth: 1))
            .padding(.horizontal, Self.margin)
            .padding(.top, Self.topPad)
            .padding(.bottom, Self.margin)
            Rectangle().fill(Color(nsColor: palette.border)).frame(height: Self.hairline)
                .padding(.bottom, Self.belowHairline)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(placeholder)
        .accessibilityValue(text)
        .accessibilityAddTraits(.isSearchField)
    }
}
