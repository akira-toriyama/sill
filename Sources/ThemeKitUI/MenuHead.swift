// ThemeKitUI — what `ThemedMenu` draws above the rows of a vertical menu: its title
// and its filter box, either one alone or both.

import SwiftUI
import AppKit
import Palette
import PaletteKit

struct MenuHead: View {
    let title: String
    let titleTint: ListTint
    let filter: MenuFilterField?
    let density: Density
    let palette: ResolvedPalette

    // The menu measures with these before SwiftUI lays out, so `body` uses no others.
    private static let hairline: CGFloat = 1
    private static let belowHairline = CGFloat(Space.xs)

    private var metrics: ListMetrics { .forDensity(density) }
    private var titleFont: NSFont { metrics.font(.sectionTitle, weight: .semibold, in: palette) }

    /// The height it takes above the rows: 0 with neither a title nor a filter.
    var bandHeight: CGFloat {
        let titleBand = title.isEmpty ? 0 : metrics.header1
        if let filter { return titleBand + filter.bandHeight }
        return title.isEmpty ? 0 : titleBand + Self.hairline + Self.belowHairline
    }

    /// The width that shows the title and the filter's placeholder whole.
    var fittingWidth: CGFloat {
        let titleWidth = title.isEmpty ? 0
            : metrics.leadingInset + ceil((title as NSString).size(withAttributes: [.font: titleFont]).width)
                + metrics.trailingInset
        return max(titleWidth, filter?.fittingWidth ?? 0)
    }

    var body: some View {
        VStack(spacing: 0) {
            if !title.isEmpty {
                Text(title)
                    .font(Font(titleFont as CTFont))
                    .foregroundStyle(Color(nsColor: titleTint.color(in: palette) ?? palette.foreground))
                    .lineLimit(1)
                    .padding(.leading, metrics.leadingInset)
                    .padding(.trailing, metrics.trailingInset)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: metrics.header1)
                    .accessibilityAddTraits(.isHeader)
            }
            if let filter {
                filter                                   // ends in a hairline of its own
            } else if !title.isEmpty {
                Rectangle().fill(Color(nsColor: palette.border)).frame(height: Self.hairline)
                    .padding(.bottom, Self.belowHairline)
            }
        }
    }
}
