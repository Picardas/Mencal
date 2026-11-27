import SwiftUI

/// The mark behind a day, month or year: the system's selected-content color for today (or this
/// month or year), a plain mark for the selection, as Calendar.app draws them, and a lighter one on
/// hover. With a namespace, the selection mark slides from cell to cell as the selection moves.
struct CalendarCellMark<S: Shape>: View {
    /// The text color on a mark: the system's color for text on the selected-content color for
    /// the current day, month or year (never a fixed white); the tertiary level outside the month
    /// or decade; the secondary level for dimmed weekends.
    static func foreground(isCurrent: Bool, isOutside: Bool, isDimmedWeekend: Bool = false) -> AnyShapeStyle {
        if isCurrent { return AnyShapeStyle(Color(nsColor: .alternateSelectedControlTextColor)) }
        if isOutside { return AnyShapeStyle(.tertiary) }
        if isDimmedWeekend { return AnyShapeStyle(.secondary) }
        return AnyShapeStyle(.primary)
    }

    let shape: S
    let isCurrent: Bool
    let isSelected: Bool
    let isHovering: Bool
    let namespace: Namespace.ID?

    var body: some View {
        if isCurrent {
            // The system's pair for alternateSelectedControlTextColor, so the text on it stays
            // legible with every accent color.
            shape.fill(Color(nsColor: .selectedContentBackgroundColor))
        } else if isSelected {
            // The system's fill levels, not fixed opacities: they strengthen with Increase
            // Contrast and follow the glass (Reduce Transparency, Liquid Glass).
            if let namespace {
                shape.fill(.fill).matchedGeometryEffect(id: "selection", in: namespace)
            } else {
                shape.fill(.fill)
            }
        } else if isHovering {
            shape.fill(.fill.secondary)
        }
    }
}
