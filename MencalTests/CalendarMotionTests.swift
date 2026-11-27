import SwiftUI
import Testing
@testable import Mencal

@Suite struct CalendarMotionTests {
    @Test func stepsSlideAndZoomsScaleWhenMotionIsAllowed() {
        #expect(CalendarMotion.step(from: .leading, reduceMotion: false) == .slide(.leading))
        #expect(CalendarMotion.zoom(reduceMotion: false) == .zoom)
    }

    @Test func withReduceMotionStepsAndZoomsDissolve() {
        #expect(CalendarMotion.step(from: .trailing, reduceMotion: true) == .dissolve)
        #expect(CalendarMotion.zoom(reduceMotion: true) == .dissolve)
    }

    @Test func withReduceMotionAnimationsAreTheSystemsDefaultFade() {
        #expect(CalendarMotion.animation(reduceMotion: true) == .default)
        #expect(CalendarMotion.todayAnimation(reduceMotion: true) == .default)
        #expect(CalendarMotion.selectionAnimation(reduceMotion: true) == .default)
    }

    @Test func theTitleRollsWhenMotionIsAllowed() {
        #expect(CalendarMotion.titleTransition(reduceMotion: false) == .numericText())
    }

    @Test func withReduceMotionTheTitleDissolves() {
        #expect(CalendarMotion.titleTransition(reduceMotion: true) == .opacity)
    }
}
