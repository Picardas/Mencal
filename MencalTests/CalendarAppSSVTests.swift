import Foundation
import Testing
@testable import Mencal

@Suite struct CalendarAppSSVTests {
    @Test(arguments: [
        "/System/Applications/Calendar.app",
        "/system/applications/calendar.app",
        "/System/Applications/Calendar.app/",
        "/System/Applications/../Applications/Calendar.app",
    ])
    func acceptsProtectedSystemCalendarPaths(path: String) {
        let url = URL(fileURLWithPath: path)
        #expect(CalendarApp.isProtectedAppleCalendarURL(url))
    }

    @Test(arguments: [
        "/System/Volumes/Data/Applications/Calendar.app",
        "/System/Volumes/Data/System/Applications/Calendar.app",
        "/System/Applications/Calendar.app/../Other.app",
        "/System/Applications/Utilities/Terminal.app",
        "/Applications/Calendar.app",
        "/Users/Shared/Calendar.app",
    ])
    func rejectsWritableOrTraversalCalendarPaths(path: String) {
        let url = URL(fileURLWithPath: path)
        #expect(!CalendarApp.isProtectedAppleCalendarURL(url))
    }

    @Test(arguments: [
        "https://example.com/System/Applications/Calendar.app",
        "ical://ekevent/123",
    ])
    func rejectsNonFileURLs(raw: String) throws {
        let url = try #require(URL(string: raw))
        #expect(!CalendarApp.isProtectedAppleCalendarURL(url))
    }

    @Test func rejectsSymlinkToWritableDirectory() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MencalSSV-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let targetApp = tempDir.appendingPathComponent("FakeCalendar.app", isDirectory: true)
        try FileManager.default.createDirectory(at: targetApp, withIntermediateDirectories: true)

        let symlinkApp = tempDir.appendingPathComponent("Calendar.app", isDirectory: false)
        try FileManager.default.createSymbolicLink(at: symlinkApp, withDestinationURL: targetApp)

        #expect(!CalendarApp.isProtectedAppleCalendarURL(symlinkApp))
    }
}
