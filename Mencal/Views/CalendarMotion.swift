import SwiftUI

/// The calendar's transitions and animations, in one place, all following Reduce Motion. With it
/// on, nothing moves: slides, zooms and the rolling title become dissolves, as in Apple's apps, and
/// the selection mark fades from day to day.
enum CalendarMotion: Equatable {
    /// The next or previous month, year or decade pushes in from `Edge`.
    case slide(Edge)
    /// Zooming between the month grid and the pickers.
    case zoom
    /// Reduce Motion: the new content cross-fades with the old.
    case dissolve

    static func step(from edge: Edge, reduceMotion: Bool) -> CalendarMotion {
        reduceMotion ? .dissolve : .slide(edge)
    }

    static func zoom(reduceMotion: Bool) -> CalendarMotion {
        reduceMotion ? .dissolve : .zoom
    }

    var transition: AnyTransition {
        switch self {
        case .slide(let edge): .push(from: edge)
        case .zoom: .scale(scale: 0.92).combined(with: .opacity)
        case .dissolve: .opacity
        }
    }

    /// Stepping, zooming and picking; the system's default short fade with Reduce Motion.
    static func animation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .default : .snappy(duration: 0.28)
    }

    /// Back to today within the month already shown.
    static func todayAnimation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .default : .smooth
    }

    /// The selection moving to another day (with Reduce Motion it fades rather than slides; see
    /// `CalendarCellMark`).
    static func selectionAnimation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .default : .bouncy(duration: 0.3)
    }

    /// The title changing: its digits roll, or with Reduce Motion it cross-fades. The roll costs
    /// memory after long browsing.
    static func titleTransition(reduceMotion: Bool) -> ContentTransition {
        reduceMotion ? .opacity : .numericText()
    }
}
