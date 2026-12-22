import CoreGraphics
import Palette

// Value types for `ThemedGridView` (#17e). Pure/Sendable so a consumer can build
// them off the main actor and pass them in.

/// How the grid distributes cells across the cross-axis.
public enum GridLayout: Sendable {
    /// A fixed number of equal-width columns (rows for a horizontal axis).
    case fixed(columns: Int)
    /// As many columns as fit, each at least `minCellWidth` wide.
    case adaptive(minCellWidth: CGFloat)

    // Here and not on `ThemedGridView`: a static of a generic type can only be read
    // with its three parameters spelled out.

    /// The space `ThemedGridView` keeps between its cells, on both axes.
    public static let gap = CGFloat(Space.md)
    /// The space `ThemedGridView` keeps around the block of cells, on all four sides.
    public static let padding = CGFloat(Space.md)
}

/// The render state of one cell, handed to the cell builder so it can add its
/// own emphasis on top of the chrome `ThemedGridView` already draws.
public struct GridCellState: Sendable {
    public let isSelected: Bool
    public let isHovered: Bool
    public let isFocused: Bool
    /// True while a live drag would drop ONTO this cell (the grid already
    /// draws the target ring; content may add its own emphasis). A `var`
    /// outside the original init — the API differ reads a changed init label
    /// set as a removal, so the DnD facets ride on defaults instead.
    public var isDropTarget: Bool = false
    /// True while this cell is the LIFTED drag source (the grid dims it).
    public var isSwapSource: Bool = false
    /// True when this render is the drag GHOST: the lifted cell drawn a second
    /// time to follow the pointer (or parked low-right of its slot by a frozen
    /// `GridPreview`), not the cell in its slot. While a drag is live the
    /// builder runs twice for the lifted element, once in the slot
    /// (`isSwapSource`) and once as the ghost (`isGhost`, every other facet
    /// false). A builder that reports geometry from inside its cell (a
    /// `GeometryReader` feeding a preference) skips it here, or the ghost's
    /// moving frame overwrites the slot's — facet's grid did (t-67hz).
    public var isGhost: Bool = false
    public init(isSelected: Bool, isHovered: Bool, isFocused: Bool) {
        self.isSelected = isSelected
        self.isHovered = isHovered
        self.isFocused = isFocused
    }
}
