import SwiftUI

/// A grid of months or years, four to a row, filling the space the month
/// grid uses so the menu's height doesn't change.
struct PeriodGrid: View {
    /// A month's or year's capsule: four fit the month grid's width.
    static let cellSize = CGSize(width: 58, height: 30)

    let items: [Periods.Item]
    let onSelect: (Periods.Item) -> Void

    @Namespace private var selectionNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Rows of four: 12 months make three rows; 13-month years (Hebrew,
        // Coptic, Ethiopic) make four.
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(Array(stride(from: 0, to: items.count, by: 4)), id: \.self) { rowStart in
                GridRow {
                    ForEach(items[rowStart..<min(rowStart + 4, items.count)]) { item in
                        PeriodCell(item: item, selectionNamespace: reduceMotion ? nil : selectionNamespace) { onSelect(item) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct PeriodCell: View {
    let item: Periods.Item
    let selectionNamespace: Namespace.ID?
    let onSelect: () -> Void

    @State private var isHovering = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: onSelect) {
            Text(item.title)
                // The system's body style (13 pt on macOS), not a fixed size.
                .font(.body.weight(item.isCurrent ? .semibold : .regular))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(foreground)
                .frame(width: PeriodGrid.cellSize.width, height: PeriodGrid.cellSize.height)
                .background {
                    CalendarCellMark(
                        shape: Capsule(),
                        isCurrent: item.isCurrent,
                        isSelected: item.isSelected,
                        isHovering: isHovering,
                        namespace: selectionNamespace
                    )
                }
                .overlay {
                    if isFocused {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 2)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .onHover { isHovering = $0 }
        .accessibilityLabel(Text(verbatim: item.accessibilityLabel))
        .accessibilityAddTraits(item.isSelected ? .isSelected : [])
    }

    private var foreground: AnyShapeStyle {
        CalendarCellMark<Capsule>.foreground(isCurrent: item.isCurrent, isOutside: item.isDimmed)
    }
}
