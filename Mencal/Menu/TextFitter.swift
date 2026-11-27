import AppKit

/// Shortens event text to the calendar's width, so a long title can't widen
/// the menu past the calendar. Text arrives already on one line and capped
/// (see `DisplayText`); it's set as a plain string, never parsed. Results
/// are kept for the menu's opening, since the same text is fitted again
/// whenever the items are rebuilt.
@MainActor
final class TextFitter {
    /// Room left after the menu's image column and insets.
    private let width: CGFloat
    private let titleFont = NSFont.menuFont(ofSize: 0)
    private let subtitleFont = NSFont.menuFont(ofSize: NSFont.smallSystemFontSize)
    private var fitted: [String: String] = [:]

    init(menuWidth: CGFloat) {
        width = max(menuWidth - 64, 80)
    }

    func title(_ text: String) -> String { fit(text, font: titleFont, key: "t" + text) }
    func subtitle(_ text: String) -> String { fit(text, font: subtitleFont, key: "s" + text) }

    private func fit(_ text: String, font: NSFont, key: String) -> String {
        if let result = fitted[key] { return result }
        let result = shortened(text, font: font)
        fitted[key] = result
        return result
    }

    private func shortened(_ text: String, font: NSFont) -> String {
        guard measure(text, font: font) > width else { return text }
        // The longest prefix (in characters) that fits with an ellipsis.
        let characters = Array(text.hasSuffix("…") ? String(text.dropLast()) : text)
        var low = 0
        var high = characters.count
        while low < high {
            let mid = (low + high + 1) / 2
            if measure(String(characters[..<mid]) + "…", font: font) <= width {
                low = mid
            } else {
                high = mid - 1
            }
        }
        return String(characters[..<low]).trimmingCharacters(in: .whitespaces) + "…"
    }

    private func measure(_ text: String, font: NSFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }
}
