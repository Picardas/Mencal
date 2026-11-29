import Foundation

/// Makes untrusted text (event titles and locations, calendar and account
/// names from shared or subscribed feeds) safe to show on one line.
nonisolated enum DisplayText {
    /// Enough for any real title; a hostile feed can carry megabytes.
    static let maxEventTextLength = 200
    /// Cap on scanned input scalars as a multiple of `limit`, so megabytes of
    /// leading whitespace or invisible formatting can't stall the UI.
    static let maxScanFactor = 8

    /// Collapses `text` onto a single plain-text line capped at `limit` Unicode scalars:
    /// - Control/whitespace scalars collapse to a single ASCII space (no leading spaces).
    /// - `.format` scalars are dropped except a ZWNJ/ZWJ (`U+200C`/`200D`) directly after a shown
    ///   character, a direction mark (`U+200E`/`200F`, `U+061C`) not right after another invisible one,
    ///   and flag tags (`U+E0020–E007F` after `U+1F3F4` or `U+E0020–E007E`).
    /// - Truncates at `limit` scalars (scanning at most `maxScanFactor * limit`), dropping a partial
    ///   trailing grapheme cluster unless lone, and appending `"…"` when `marksCut` is true.
    static func line(_ text: String, limit: Int = maxEventTextLength, marksCut: Bool = true) -> String {
        let clampedLimit = max(0, limit)
        let (product, overflow) = clampedLimit.multipliedReportingOverflow(by: maxScanFactor)
        let scanLimit = overflow ? Int.max : product
        var scalars = String.UnicodeScalarView()
        var pendingSpace = false
        var isCut = false
        var previous: Unicode.Scalar?
        var scanned = 0
        for scalar in text.unicodeScalars {
            if scanned >= scanLimit {
                isCut = !scalars.isEmpty
                break
            }
            scanned += 1
            if isSpace(scalar) {
                pendingSpace = !scalars.isEmpty
                continue
            }
            if isDropped(scalar, after: pendingSpace ? nil : previous) { continue }
            let needed = pendingSpace ? 2 : 1
            guard scalars.count + needed <= clampedLimit else {
                isCut = true
                if !pendingSpace { dropSplitCharacter(&scalars, before: scalar) }
                break
            }
            if pendingSpace { scalars.append(" ") }
            scalars.append(scalar)
            previous = scalar
            pendingSpace = false
        }
        return isCut && marksCut ? String(scalars) + "…" : String(scalars)
    }

    /// Leaves out the last character if `next`, which didn't fit, belongs to it, so "…" never
    /// follows half a flag or an accent without its letter. A lone character is kept as cut.
    private static func dropSplitCharacter(_ scalars: inout String.UnicodeScalarView, before next: Unicode.Scalar) {
        let kept = String(scalars)
        var extended = kept.unicodeScalars
        extended.append(next)
        guard String(extended).count == kept.count, kept.count > 1 else { return }
        var trimmed = kept
        trimmed.removeLast()
        scalars = trimmed.trimmingCharacters(in: .whitespaces).unicodeScalars
    }

    /// Whether `text` shows anything: not only spaces, invisible characters
    /// or blank-looking fillers.
    static func isVisible(_ text: String) -> Bool {
        text.unicodeScalars.contains {
            !isSpace($0) && $0.properties.generalCategory != .format && !isBlankFiller($0)
        }
    }

    private static func isSpace(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .lineSeparator, .paragraphSeparator, .spaceSeparator: true
        default: scalar.properties.isWhitespace
        }
    }

    /// Invisible formatting characters, except the ones real text needs.
    private static func isDropped(_ scalar: Unicode.Scalar, after previous: Unicode.Scalar?) -> Bool {
        switch scalar.value {
        // A joiner joins only what's right before it: never at the start, after a space, or after
        // another invisible scalar (so runs collapse to one and can't pad text).
        case 0x200C, 0x200D: previous.map { $0.properties.generalCategory == .format } ?? true
        // A direction mark may lead a run of text, but once is enough.
        case 0x200E, 0x200F, 0x061C: previous?.properties.generalCategory == .format
        // Tags spell out a subdivision flag after the black flag (U+1F3F4); anywhere else they
        // would only pad text invisibly.
        // The cancel tag (U+E007F) ends the flag, so nothing more joins it.
        case 0xE0020...0xE007F: !(previous.map { $0.value == 0x1F3F4 || (0xE0020...0xE007E).contains($0.value) } ?? false)
        default: scalar.properties.generalCategory == .format
        }
    }

    /// Letters that draw as nothing (Hangul and Braille blanks).
    private static func isBlankFiller(_ scalar: Unicode.Scalar) -> Bool {
        [0x115F, 0x1160, 0x2800, 0x3164, 0xFFA0].contains(scalar.value)
    }
}
