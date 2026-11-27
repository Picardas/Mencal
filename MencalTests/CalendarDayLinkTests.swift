import Foundation
import Testing
@testable import Mencal

@Suite struct CalendarDayLinkTests {
    @Test func dayLinkUsesReferenceDateSeconds() throws {
        let referenceEpoch = Date(timeIntervalSinceReferenceDate: 0)
        #expect(try #require(CalendarApp.dayLink(for: referenceEpoch)).absoluteString == "calshow:0")

        let day = Date(timeIntervalSinceReferenceDate: 816_912_000.75)
        #expect(try #require(CalendarApp.dayLink(for: day)).absoluteString == "calshow:816912000")

        let beforeEpoch = Date(timeIntervalSinceReferenceDate: -86_400)
        #expect(try #require(CalendarApp.dayLink(for: beforeEpoch)).absoluteString == "calshow:-86400")
    }

    @Test func dayLinkReturnsNilForNonFiniteDates() {
        #expect(CalendarApp.dayLink(for: Date(timeIntervalSinceReferenceDate: .nan)) == nil)
        #expect(CalendarApp.dayLink(for: Date(timeIntervalSinceReferenceDate: .infinity)) == nil)
        #expect(CalendarApp.dayLink(for: Date(timeIntervalSinceReferenceDate: -.infinity)) == nil)
    }
}
