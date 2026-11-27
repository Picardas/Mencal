import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import Mencal

/// "The scroll wheel moves a month": a mouse wheel's clicks and trackpad swipes reach the calendar as steps.
@MainActor
@Suite struct CalendarHostingViewTests {
    /// A mouse wheel's click (line units, so no precise deltas): negative rolls it down.
    private func wheel(_ lines: Int32, horizontal: Int32 = 0, timestamp: TimeInterval = 10) throws -> NSEvent {
        let event = try #require(CGEvent(
            scrollWheelEvent2Source: nil,
            units: .line,
            wheelCount: 2,
            wheel1: lines,
            wheel2: horizontal,
            wheel3: 0
        ))
        event.timestamp = CGEventTimestamp(timestamp * 1_000_000_000)
        return try #require(NSEvent(cgEvent: event))
    }

    /// A trackpad or Magic Mouse scroll event (pixel units, so `hasPreciseScrollingDeltas` is true).
    private func trackpad(
        dx: Int32,
        dy: Int32 = 0,
        phase: CGScrollPhase? = nil,
        momentum: CGMomentumScrollPhase = .none,
        timestamp: TimeInterval = 10
    ) throws -> NSEvent {
        let event = try #require(CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 2,
            wheel1: dy,
            wheel2: dx,
            wheel3: 0
        ))
        event.timestamp = CGEventTimestamp(timestamp * 1_000_000_000)
        if let phase {
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
        }
        if momentum != .none {
            event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: Int64(momentum.rawValue))
        }
        return try #require(NSEvent(cgEvent: event))
    }

    private func makeView(swipeEnabled: Bool = true) -> (CalendarHostingView<EmptyView>, CalendarGestures) {
        let gestures = CalendarGestures()
        let view = CalendarHostingView(rootView: EmptyView())
        view.gestures = gestures
        view.isSwipeTrackingEnabled = { swipeEnabled }
        return (view, gestures)
    }

    private func steps(after event: NSEvent) -> Int {
        let (view, gestures) = makeView()
        view.scrollWheel(with: event)
        return gestures.takeSteps()
    }

    @Test func aWheelClickMovesOneStepEachWay() throws {
        let down = try wheel(-1), up = try wheel(1)
        #expect(!down.hasPreciseScrollingDeltas)
        let forward = steps(after: down)
        let backward = steps(after: up)
        #expect(abs(forward) == 1)
        #expect(backward == -forward)
        // Rolling the wheel down (toward you) goes forward, whatever the scroll direction setting.
        let rolledDown = down.isDirectionInvertedFromDevice ? down.scrollingDeltaY > 0 : down.scrollingDeltaY < 0
        #expect(forward == (rolledDown ? 1 : -1))
    }

    @Test func aWheelEventWithNoMovementIsNoStep() throws {
        #expect(steps(after: try wheel(0)) == 0)
    }

    @Test func trackpadHorizontalSwipeCrossesThresholdOncePerGesture() throws {
        let (view, gestures) = makeView()

        let began = try trackpad(dx: 15, phase: .began, timestamp: 1.0)
        #expect(began.hasPreciseScrollingDeltas)
        view.scrollWheel(with: began)
        #expect(gestures.takeSteps() == 0)

        // Reaching exact threshold (30 pt) does not trigger; strictly > 30 pt does.
        view.scrollWheel(with: try trackpad(dx: 15, phase: .changed, timestamp: 1.02))
        #expect(gestures.takeSteps() == 0)

        let crossing = try trackpad(dx: 1, phase: .changed, timestamp: 1.04)
        view.scrollWheel(with: crossing)
        let expectedFirst = (crossing.isDirectionInvertedFromDevice ? 1 : -1) < 0 ? 1 : -1
        #expect(gestures.takeSteps() == expectedFirst)

        // Further sideways movement in the same gesture must not emit another step.
        view.scrollWheel(with: try trackpad(dx: 50, phase: .changed, timestamp: 1.06))
        view.scrollWheel(with: try trackpad(dx: 50, phase: .changed, timestamp: 1.08))
        #expect(gestures.takeSteps() == 0)

        view.scrollWheel(with: try trackpad(dx: 0, phase: .ended, timestamp: 1.10))
        #expect(gestures.takeSteps() == 0)

        // A new gesture in the opposite direction steps once the other way.
        view.scrollWheel(with: try trackpad(dx: -40, phase: .began, timestamp: 1.20))
        view.scrollWheel(with: try trackpad(dx: 0, phase: .ended, timestamp: 1.22))
        #expect(gestures.takeSteps() == -expectedFirst)

        // Phase-less events reset after a > 0.3s pause, but accumulate within 0.3s.
        view.scrollWheel(with: try trackpad(dx: 20, timestamp: 2.0))
        view.scrollWheel(with: try trackpad(dx: 20, timestamp: 2.4))
        #expect(gestures.takeSteps() == 0)
        view.scrollWheel(with: try trackpad(dx: 20, timestamp: 2.5))
        #expect(gestures.takeSteps() == expectedFirst)
    }

    @Test func trackpadMomentumAndVerticalDriftDoNotStep() throws {
        let (view, gestures) = makeView()

        // Momentum coast after lifting fingers is ignored.
        view.scrollWheel(with: try trackpad(dx: 60, momentum: .begin, timestamp: 1.0))
        view.scrollWheel(with: try trackpad(dx: 60, momentum: .continuous, timestamp: 1.02))
        view.scrollWheel(with: try trackpad(dx: 60, momentum: .end, timestamp: 1.04))
        #expect(gestures.takeSteps() == 0)

        // A vertical gesture that drifts sideways stays locked to .vertical for the whole gesture.
        view.scrollWheel(with: try trackpad(dx: 5, dy: 20, phase: .began, timestamp: 2.0))
        view.scrollWheel(with: try trackpad(dx: 80, dy: 0, phase: .changed, timestamp: 2.02))
        view.scrollWheel(with: try trackpad(dx: 80, dy: 0, phase: .ended, timestamp: 2.04))
        #expect(gestures.takeSteps() == 0)

        // After .ended resets state, a fresh horizontal swipe works normally.
        view.scrollWheel(with: try trackpad(dx: 40, dy: 0, phase: .began, timestamp: 2.10))
        view.scrollWheel(with: try trackpad(dx: 0, dy: 0, phase: .ended, timestamp: 2.12))
        #expect(abs(gestures.takeSteps()) == 1)
    }

    @Test func trackpadSwipeFlipsInRightToLeftAndHonorsSystemSetting() throws {
        let (view, gestures) = makeView(swipeEnabled: false)

        // Disabled setting ignores horizontal swipes.
        view.scrollWheel(with: try trackpad(dx: 50, phase: .began, timestamp: 1.0))
        view.scrollWheel(with: try trackpad(dx: 0, phase: .ended, timestamp: 1.02))
        #expect(gestures.takeSteps() == 0)

        view.isSwipeTrackingEnabled = { true }
        view.userInterfaceLayoutDirection = .leftToRight
        view.scrollWheel(with: try trackpad(dx: 50, phase: .began, timestamp: 2.0))
        view.scrollWheel(with: try trackpad(dx: 0, phase: .ended, timestamp: 2.02))
        let ltrStep = gestures.takeSteps()
        #expect(abs(ltrStep) == 1)

        view.userInterfaceLayoutDirection = .rightToLeft
        view.scrollWheel(with: try trackpad(dx: 50, phase: .began, timestamp: 3.0))
        view.scrollWheel(with: try trackpad(dx: 0, phase: .ended, timestamp: 3.02))
        #expect(gestures.takeSteps() == -ltrStep)

        view.scrollWheel(with: try trackpad(dx: -50, phase: .began, timestamp: 4.0))
        view.scrollWheel(with: try trackpad(dx: 0, phase: .ended, timestamp: 4.02))
        #expect(gestures.takeSteps() == ltrStep)
    }

    @Test func horizontalMouseWheelStepsWhenVerticalDeltaIsZero() throws {
        let left = try wheel(0, horizontal: -1, timestamp: 1.0)
        let right = try wheel(0, horizontal: 1, timestamp: 2.0)
        #expect(!left.hasPreciseScrollingDeltas)
        #expect(left.scrollingDeltaY == 0)
        #expect(left.scrollingDeltaX != 0)

        let leftStep = steps(after: left)
        let rightStep = steps(after: right)
        #expect(abs(leftStep) == 1)
        #expect(rightStep == -leftStep)
        let expectedLeft = (left.isDirectionInvertedFromDevice ? left.scrollingDeltaX > 0 : left.scrollingDeltaX < 0) ? 1 : -1
        #expect(leftStep == expectedLeft)

        // When vertical delta is also present, vertical delta takes precedence.
        let both = try wheel(-1, horizontal: 1, timestamp: 3.0)
        let expectedBoth = (both.isDirectionInvertedFromDevice ? both.scrollingDeltaY > 0 : both.scrollingDeltaY < 0) ? 1 : -1
        #expect(steps(after: both) == expectedBoth)
    }
}
