import CoreGraphics
import EventKit
import Foundation
import Testing
@testable import Mencal

@Suite struct EventReaderColorTests {
    private nonisolated static func resolveColors() -> (isMainThread: Bool, usesFallbackWhenNil: Bool, preservesSetColor: Bool) {
        let store = EKEventStore()
        let nilColorCalendar = EKCalendar(for: .event, eventStore: store)
        nilColorCalendar.cgColor = nil
        let fallbackResolved = EventReader.color(of: nilColorCalendar)

        let customColor = CGColor(srgbRed: 0.85, green: 0.25, blue: 0.15, alpha: 1)
        let coloredCalendar = EKCalendar(for: .event, eventStore: store)
        coloredCalendar.cgColor = customColor
        let customResolved = EventReader.color(of: coloredCalendar)

        return (
            Thread.isMainThread,
            fallbackResolved == EventReader.fallbackColor,
            customResolved == customColor
        )
    }

    @Test func usesCalendarCGColorWhenPresentAndFallbackOffMainThread() async {
        let result = await Task.detached {
            Self.resolveColors()
        }.value

        #expect(!result.isMainThread)
        #expect(result.usesFallbackWhenNil)
        #expect(result.preservesSetColor)
    }
}
