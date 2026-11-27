import Foundation
import Testing
@testable import Mencal

@MainActor
@Suite struct CalendarGesturesTests {
    @Test func stepsAddUpUntilTheViewTakesThem() {
        let gestures = CalendarGestures()
        gestures.step(1)
        gestures.step(1)
        gestures.step(1)
        #expect(gestures.takeSteps() == 3)
        #expect(gestures.takeSteps() == 0)
    }

    @Test func everyStepChangesTheSerial() {
        let gestures = CalendarGestures()
        gestures.step(1)
        let first = gestures.serial
        gestures.step(-1)
        #expect(gestures.serial != first)
        // Opposite steps cancel out, so the view moves nowhere.
        #expect(gestures.takeSteps() == 0)
    }

    @Test func pendingStepsAreClampedToMaxPendingSteps() {
        let gestures = CalendarGestures()
        for _ in 0..<10 { gestures.step(1) }
        #expect(gestures.takeSteps() == CalendarGestures.maxPendingSteps)
        for _ in 0..<10 { gestures.step(-1) }
        #expect(gestures.takeSteps() == -CalendarGestures.maxPendingSteps)
    }

    @Test func wheelStepsHonorSameDirectionCooldown() {
        let gestures = CalendarGestures()
        gestures.wheelStep(1, at: 10.0)
        // Same direction within cooldown is dropped.
        gestures.wheelStep(1, at: 10.05)
        #expect(gestures.takeSteps() == 1)

        // Opposite direction fires immediately without waiting for cooldown.
        gestures.wheelStep(-1, at: 10.06)
        #expect(gestures.takeSteps() == -1)

        // Same direction once cooldown has elapsed fires again.
        gestures.wheelStep(-1, at: 10.06 + CalendarGestures.wheelCooldown + 0.01)
        #expect(gestures.takeSteps() == -1)
    }
}
