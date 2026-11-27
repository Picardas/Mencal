import Testing
@testable import Mencal

@Suite struct OpeningStagesTests {
    @Test func theLineListsEveryStageInTheOrderTheyRunThenTheTotal() {
        var stages = OpeningStages()
        // Recorded out of order: the line's order is the stages' own.
        stages.record(.store, .microseconds(20))
        stages.record(.layout, .microseconds(31_640))
        stages.record(.access, .microseconds(120))
        for stage in OpeningStages.Stage.allCases where stages.durations[stage] == nil {
            stages.record(stage, .microseconds(1_000))
        }
        #expect(stages.line == "Opening stages: access 0.1 ms, ticker 1.0 ms, calendarApp 1.0 ms, hostingView 1.0 ms, "
                + "layout 31.6 ms, fittingSize 1.0 ms, menuItem 1.0 ms, eventItems 1.0 ms, glassCorner 1.0 ms, "
                + "grayHighlight 1.0 ms, store 0.0 ms; total 39.8 ms")
    }

    @Test func aStageThatDidntRunIsListedAsNone() {
        var stages = OpeningStages()
        stages.record(.glassCorner, .microseconds(60))
        stages.record(.store, .microseconds(10))
        #expect(stages.line == "Opening stages: access none, ticker none, calendarApp none, hostingView none, "
                + "layout none, fittingSize none, menuItem none, eventItems none, glassCorner 0.1 ms, "
                + "grayHighlight none, store 0.0 ms; total 0.1 ms")
        #expect(OpeningStages().line.hasSuffix("store none; total 0.0 ms"))
    }

    @Test func aStageThatRunsTwiceCountsBoth() {
        var stages = OpeningStages()
        stages.record(.eventItems, .milliseconds(2))
        stages.record(.eventItems, .microseconds(1_500))
        #expect(stages.durations[.eventItems] == .microseconds(3_500))
        #expect(stages.total == .microseconds(3_500))
    }

    @Test func millisecondsRoundHalfAwayFromZeroAcrossWholeSeconds() {
        #expect(OpeningStages.milliseconds(.zero) == "0.0")
        #expect(OpeningStages.milliseconds(.microseconds(49)) == "0.0")
        #expect(OpeningStages.milliseconds(.microseconds(50)) == "0.1")
        #expect(OpeningStages.milliseconds(.nanoseconds(91_949_999)) == "91.9")
        #expect(OpeningStages.milliseconds(.milliseconds(1_234) + .microseconds(560)) == "1234.6")
        #expect(OpeningStages.milliseconds(.microseconds(-49)) == "0.0")
        #expect(OpeningStages.milliseconds(.microseconds(-250)) == "-0.3")
        #expect(OpeningStages.milliseconds(.zero - .milliseconds(1_234) - .microseconds(560)) == "-1234.6")
    }

    @Test func momentsAreOffsetFromAnOrigin() {
        let click = ContinuousClock.now
        var stages = OpeningStages()
        stages.mark(.prepareBegan, at: click.advanced(by: .milliseconds(3)))
        stages.mark(.willOpenEnded, at: click.advanced(by: .milliseconds(48)))
        stages.mark(.prepareEnded, at: click.advanced(by: .milliseconds(-2)))
        let offsets = stages.offsets(from: click)
        #expect(offsets == [.prepareBegan: .milliseconds(3), .willOpenEnded: .milliseconds(48),
                            .prepareEnded: .milliseconds(-2)])
    }

    @Test func secondsKeepTheFraction() {
        #expect(OpeningStages.seconds(.milliseconds(1_250)) == 1.25)
        #expect(OpeningStages.seconds(.microseconds(-500)) == -0.0005)
    }
}
