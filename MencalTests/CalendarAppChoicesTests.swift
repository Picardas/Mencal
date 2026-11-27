import AppKit
import Testing
@testable import Mencal

/// The lookup behind Settings' calendar-app pop-up, with Launch Services and the icons replaced by
/// counting stand-ins.
@MainActor
@Suite struct CalendarAppChoicesTests {
    private final class Counts {
        var compatible = 0
        var systemDefault = 0
        var icons: [URL] = []
    }

    private func lookUp(apps: [CalendarApp], default defaultApp: CalendarApp, _ counts: Counts) -> CalendarAppChoices {
        CalendarAppChoices.lookUp(
            compatible: {
                counts.compatible += 1
                return apps
            },
            systemDefault: {
                counts.systemDefault += 1
                return defaultApp
            },
            icon: { url in
                counts.icons.append(url)
                return NSImage(size: NSSize(width: 512, height: 512))
            }
        )
    }

    @Test func nothingIsLookedUpUntilAsked() {
        let choices = CalendarAppChoices.empty
        #expect(choices.apps.isEmpty)
        #expect(choices.defaultApp == nil)
        #expect(choices.icon(for: .appleCalendar) == nil)
    }

    @Test func eachLookupHappensOnceAndEachAppsIconLoadsOnce() {
        let counts = Counts()
        let calendar = CalendarApp.appleCalendar
        let choices = lookUp(apps: [calendar], default: calendar, counts)
        #expect(counts.compatible == 1)
        #expect(counts.systemDefault == 1)
        // The default is also in the list: one icon for both.
        #expect(counts.icons == [calendar.url])
        #expect(choices.apps == [calendar])
        #expect(choices.defaultApp == calendar)
        // Reading the icons again loads nothing.
        _ = choices.icon(for: calendar)
        _ = choices.icon(for: calendar)
        #expect(counts.icons.count == 1)
    }

    @Test func theDefaultHasAnIconEvenWhenItIsntListed() {
        let counts = Counts()
        let calendar = CalendarApp.appleCalendar
        let choices = lookUp(apps: [], default: calendar, counts)
        #expect(counts.icons == [calendar.url])
        #expect(choices.icon(for: calendar) != nil)
    }

    @Test func iconsAreSixteenPoints() {
        let calendar = CalendarApp.appleCalendar
        let choices = lookUp(apps: [calendar], default: calendar, Counts())
        #expect(choices.icon(for: calendar)?.size == NSSize(width: 16, height: 16))
    }
}
