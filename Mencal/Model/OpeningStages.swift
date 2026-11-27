/// Per-opening stage durations and moments (timing only; no event or calendar data) logged once
/// per menu opening at debug level and mirrored as Instruments signposts.
nonisolated struct OpeningStages: Sendable, Equatable {
    enum Stage: String, CaseIterable, Sendable {
        case access
        case ticker
        case calendarApp
        case hostingView
        case layout
        case fittingSize
        case menuItem
        case eventItems
        case glassCorner
        case grayHighlight
        case store
    }

    enum Moment: String, CaseIterable, Sendable {
        case prepareBegan, prepareEnded, willOpenBegan, willOpenEnded
    }

    private(set) var durations: [Stage: Duration] = [:]
    private(set) var moments: [Moment: ContinuousClock.Instant] = [:]

    /// Adds `duration` to `stage` (a stage that runs twice counts both).
    mutating func record(_ stage: Stage, _ duration: Duration) {
        durations[stage, default: .zero] += duration
    }

    mutating func mark(_ moment: Moment, at instant: ContinuousClock.Instant) {
        moments[moment] = instant
    }

    /// Every stage that ran, added up.
    var total: Duration { durations.values.reduce(.zero, +) }

    /// Each moment's offset from `origin` (the click, say); negative when it came first.
    func offsets(from origin: ContinuousClock.Instant) -> [Moment: Duration] {
        moments.mapValues { origin.duration(to: $0) }
    }

    /// One line for the log: every stage in the order they run, then the total.
    var line: String {
        let parts = Stage.allCases.map { stage in
            durations[stage].map { "\(stage.rawValue) \(Self.milliseconds($0)) ms" } ?? "\(stage.rawValue) none"
        }
        return "Opening stages: " + parts.joined(separator: ", ") + "; total \(Self.milliseconds(total)) ms"
    }

    /// Milliseconds to one decimal place, rounded half away from zero ("12.4", "-0.3").
    static func milliseconds(_ duration: Duration) -> String {
        let (seconds, attoseconds) = duration.components
        // Tenths of a millisecond are 10^14 attoseconds; the components share a sign.
        let tenths = seconds * 10_000 + (attoseconds + (attoseconds < 0 ? -1 : 1) * 50_000_000_000_000)
            / 100_000_000_000_000
        let sign = tenths < 0 ? "-" : ""
        return "\(sign)\(abs(tenths) / 10).\(abs(tenths) % 10)"
    }

    /// `duration` in seconds, for reports that count in seconds.
    static func seconds(_ duration: Duration) -> Double {
        let (seconds, attoseconds) = duration.components
        return Double(seconds) + Double(attoseconds) / 1e18
    }
}
