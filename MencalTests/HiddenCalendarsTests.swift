import Foundation
import Testing
@testable import Mencal

/// Hidden calendars by record (HiddenCalendars): found by identifier, again by salted name hashes
/// only when a calendar's identifier changed and the name is unambiguous, with 30-day orphan
/// retention and migration from 1.1.2/1.2 formats.
@Suite struct HiddenCalendarsTests {
    private func calendar(_ id: String, _ title: String, account: String = "iCloud", source: String = "icloud-1") -> CalendarIdentity {
        CalendarIdentity(id: id, sourceID: source, account: account, title: title)
    }

    private var work: CalendarIdentity { calendar("work-1", "Work") }
    private var home: CalendarIdentity { calendar("home-1", "Home") }
    private var day0: Date { Date(timeIntervalSince1970: 1_800_000_000) }

    private func hiding(
        _ calendars: CalendarIdentity...,
        among all: [CalendarIdentity],
        now: Date = Date()
    ) -> HiddenCalendars {
        var hidden = HiddenCalendars()
        for calendar in calendars { hidden.setHidden(true, calendar: calendar, among: all, now: now) }
        return hidden
    }

    @Test func aHiddenCalendarIsHiddenByIdentifier() {
        let hidden = hiding(work, among: [work, home])
        #expect(hidden.hiddenIDs(among: [work, home]) == ["work-1"])
    }

    @Test func twoCalendarsWithTheSameAccountAndTitleHideSeparately() {
        // Two "Work" calendars in two accounts both called "iCloud", or in one account.
        let first = calendar("work-a", "Work", source: "icloud-1")
        let second = calendar("work-b", "Work", source: "icloud-2")
        let sameAccount = calendar("work-c", "Work", source: "icloud-1")
        let all = [first, second, sameAccount]
        let hidden = hiding(first, among: all)
        #expect(hidden.hiddenIDs(among: all) == ["work-a"])
        // Showing one leaves the other hidden.
        var both = hiding(first, second, among: all)
        both.setHidden(false, calendar: first, among: all)
        #expect(both.hiddenIDs(among: all) == ["work-b"])
    }

    @Test func showingARenamedCalendarForgetsItsOldName() {
        // Hidden as "Work", renamed "Office" (same identifier), then shown: no record remains, so a new
        // "Work" calendar later isn't hidden.
        var hidden = hiding(work, among: [work])
        let renamed = calendar("work-1", "Office")
        hidden = hidden.reconciled(with: [renamed]) ?? hidden
        hidden.setHidden(false, calendar: renamed, among: [renamed])
        #expect(hidden.records.isEmpty)
        let newWork = calendar("work-9", "Work")
        #expect(hidden.hiddenIDs(among: [renamed, newWork]).isEmpty)
    }

    @Test func aCalendarThatComesBackWithANewIDAfterAResyncStaysHidden() throws {
        let hidden = hiding(work, among: [work, home])
        let resynced = calendar("work-2", "Work")
        #expect(hidden.hiddenIDs(among: [resynced, home]) == ["work-2"])
        let kept = try #require(hidden.reconciled(with: [resynced, home]))
        #expect(kept.ids == ["work-2"])
        // Gone for a while (mid-sync, or the account removed): its record waits for it.
        let gone = kept.reconciled(with: [home]) ?? kept
        #expect(gone.hiddenIDs(among: [home]).isEmpty)
        #expect(gone.hiddenIDs(among: [calendar("work-3", "Work"), home]) == ["work-3"])
    }

    @Test func anOrphanMatchingTwoCalendarsByNameHidesNeither() {
        let hidden = hiding(work, among: [work])
        // The account was re-added, and now has two calendars called "Work".
        let twins = [calendar("work-x", "Work"), calendar("work-y", "Work")]
        #expect(hidden.hiddenIDs(among: twins).isEmpty)
        #expect(hidden.reconciled(with: twins) == nil)
    }

    @Test func anOrphanMatchesItsOwnAccountFirst() {
        let hidden = hiding(work, among: [work])
        // Another account with the same name has a "Work" too: the orphan's own account wins.
        let own = calendar("work-2", "Work", source: "icloud-1")
        let other = calendar("work-3", "Work", source: "icloud-2")
        #expect(hidden.hiddenIDs(among: [own, other]) == ["work-2"])
    }

    @Test func anEmptyListMidSyncChangesNothing() {
        #expect(hiding(work, among: [work]).reconciled(with: []) == nil)
    }

    @Test func nothingChangedGivesNil() {
        #expect(hiding(work, among: [work, home]).reconciled(with: [work, home]) == nil)
    }

    // MARK: - Stored, salted, migrated, and retained for 30 days

    private func old(_ defaults: UserDefaults, ids: [String], names: [(String, String)]) {
        defaults.set(ids, forKey: PrefKey.hiddenCalendarIDs)
        defaults.set(names.map { HiddenCalendars.nameKey(account: $0.0, title: $0.1) }, forKey: PrefKey.hiddenCalendarNames)
    }

    @Test func savedCalendarsLoadAgain() {
        withTestDefaults { defaults in
            let hidden = hiding(work, home, among: [work, home])
            hidden.save(to: defaults)
            #expect(HiddenCalendars(defaults: defaults) == hidden)
        }
    }

    @Test func freshEmptyDefaultsAreNotModifiedOnLoad() {
        withTestDefaults { defaults in
            let hidden = HiddenCalendars(defaults: defaults)
            #expect(hidden.records.isEmpty)
            #expect(defaults.object(forKey: PrefKey.hiddenCalendars) == nil)
            #expect(defaults.object(forKey: PrefKey.hiddenCalendarsSalt) == nil)
        }
    }

    @Test func savingStoresNoPlaintextAndRemovesLegacyKeys() throws {
        try withTestDefaults { defaults in
            old(defaults, ids: ["stale"], names: [("Stale", "Old")])
            let hidden = hiding(work, home, among: [work, home], now: day0)
            hidden.save(to: defaults)
            #expect(defaults.object(forKey: PrefKey.hiddenCalendarIDs) == nil)
            #expect(defaults.object(forKey: PrefKey.hiddenCalendarNames) == nil)
            #expect(defaults.data(forKey: PrefKey.hiddenCalendarsSalt)?.count == 32)
            let stored = try #require(defaults.array(forKey: PrefKey.hiddenCalendars) as? [[String: String]])
            #expect(stored.count == 2)
            for entry in stored {
                #expect(entry["account"] == nil)
                #expect(entry["title"] == nil)
                #expect(entry["sourceID"] == nil)
                #expect(entry["sourceTitleHash"]?.isEmpty == false)
                #expect(entry["nameHash"]?.isEmpty == false)
                let joined = entry.values.joined(separator: " ")
                #expect(!joined.contains("iCloud"))
                #expect(!joined.contains("icloud-1"))
                #expect(!joined.contains("Work"))
                #expect(!joined.contains("Home"))
            }
        }
    }

    @Test func eachInstanceUsesItsOwnSalt() throws {
        try withTestDefaults { firstDefaults in
            try withTestDefaults { secondDefaults in
                hiding(work, among: [work], now: day0).save(to: firstDefaults)
                hiding(work, among: [work], now: day0).save(to: secondDefaults)
                let firstSalt = try #require(firstDefaults.data(forKey: PrefKey.hiddenCalendarsSalt))
                let secondSalt = try #require(secondDefaults.data(forKey: PrefKey.hiddenCalendarsSalt))
                #expect(firstSalt != secondSalt)
                let firstStored = try #require(firstDefaults.array(forKey: PrefKey.hiddenCalendars) as? [[String: String]])
                let secondStored = try #require(secondDefaults.array(forKey: PrefKey.hiddenCalendars) as? [[String: String]])
                #expect(firstStored[0]["sourceTitleHash"] != secondStored[0]["sourceTitleHash"])
                #expect(firstStored[0]["nameHash"] != secondStored[0]["nameHash"])
                #expect(HiddenCalendars(defaults: firstDefaults).hiddenIDs(among: [calendar("work-2", "Work")]) == ["work-2"])
                #expect(HiddenCalendars(defaults: secondDefaults).hiddenIDs(among: [calendar("work-2", "Work")]) == ["work-2"])
            }
        }
    }

    @Test func oldIDsAndNamesAreMigratedAtLoadWithoutEventKit() {
        withTestDefaults { defaults in
            // 1.1.2 hid Work (by both lists) and, by name only, "Holidays" (its identifier long gone).
            old(defaults, ids: ["work-1"], names: [("iCloud", "Work"), ("iCloud", "Holidays")])
            let hidden = HiddenCalendars(defaults: defaults)
            #expect(hidden.ids == ["work-1"])
            #expect(hidden.records.filter(\.isLegacy).count == 2)
            #expect(defaults.object(forKey: PrefKey.hiddenCalendarIDs) == nil)
            #expect(defaults.object(forKey: PrefKey.hiddenCalendarNames) == nil)
            #expect(defaults.data(forKey: PrefKey.hiddenCalendarsSalt)?.count == 32)
            let holidays = calendar("hol-2", "Holidays")
            #expect(hidden.hiddenIDs(among: [work, home, holidays]) == ["work-1", "hol-2"])
        }
    }

    @Test func aLegacyNameKeyNeverHidesALaterSameNamedCalendar() throws {
        try withTestDefaults { defaults in
            old(defaults, ids: ["work-1"], names: [("iCloud", "Work")])
            let migrated = HiddenCalendars(defaults: defaults)
            // Still there, hidden by identifier: the old "Work" key is its own, and goes.
            let reconciled = try #require(migrated.reconciled(with: [work]))
            let keepsLegacy = reconciled.records.contains { $0.isLegacy }
            #expect(!keepsLegacy)
            // A second "Work" calendar added later isn't hidden, before or after that reconcile.
            let second = calendar("work-2", "Work")
            #expect(migrated.hiddenIDs(among: [work, second]) == ["work-1"])
            #expect(reconciled.hiddenIDs(among: [work, second]) == ["work-1"])
        }
    }

    @Test func v12PlaintextRecordsAreMigratedAndScrubbedImmediately() throws {
        try withTestDefaults { defaults in
            defaults.set([
                ["id": "work-1", "sourceID": "icloud-1", "account": "iCloud", "title": "Work"],
                ["sourceID": "icloud-1", "account": "iCloud", "title": "Holidays"],
            ], forKey: PrefKey.hiddenCalendars)
            old(defaults, ids: ["work-1"], names: [("iCloud", "Work"), ("iCloud", "Holidays")])
            let loaded = HiddenCalendars(defaults: defaults)
            #expect(defaults.object(forKey: PrefKey.hiddenCalendarIDs) == nil)
            #expect(defaults.object(forKey: PrefKey.hiddenCalendarNames) == nil)
            #expect(defaults.data(forKey: PrefKey.hiddenCalendarsSalt)?.count == 32)
            let scrubbed = try #require(defaults.array(forKey: PrefKey.hiddenCalendars) as? [[String: String]])
            #expect(scrubbed.allSatisfy { $0["account"] == nil && $0["title"] == nil && $0["sourceID"] == nil })
            let resyncedWork = calendar("work-2", "Work", source: "icloud-1")
            let otherAccountWork = calendar("work-other", "Work", source: "icloud-2")
            let holidays = calendar("hol-2", "Holidays", source: "icloud-1")
            #expect(loaded.hiddenIDs(among: [resyncedWork, otherAccountWork, home, holidays]) == ["work-2", "hol-2"])
            #expect(HiddenCalendars(defaults: defaults) == loaded)
        }
    }

    @Test func v12DowngradeEditedLegacyListsAreHonoredDuringMigration() {
        withTestDefaults { defaults in
            defaults.set([
                ["id": "work-1", "sourceID": "icloud-1", "account": "iCloud", "title": "Work"],
            ], forKey: PrefKey.hiddenCalendars)
            // 1.1.2, after a downgrade, showed Work and hid Home: only its two lists changed.
            old(defaults, ids: ["home-1"], names: [("iCloud", "Home")])
            let hidden = HiddenCalendars(defaults: defaults)
            #expect(hidden.hiddenIDs(among: [work, home]) == ["home-1"])
            #expect(defaults.object(forKey: PrefKey.hiddenCalendarIDs) == nil)
            #expect(defaults.object(forKey: PrefKey.hiddenCalendarNames) == nil)
            #expect(HiddenCalendars(defaults: defaults) == hidden)
        }
    }

    @Test func unmatchedOrphansAreKeptForThirtyDaysThenPruned() throws {
        let hidden = hiding(work, among: [work, home], now: day0)
        let beforeCutoff = day0.addingTimeInterval(HiddenCalendars.orphanRetention - 1)
        #expect(hidden.reconciled(with: [home], now: beforeCutoff) == nil)
        #expect(hidden.hiddenIDs(among: [calendar("work-2", "Work"), home]) == ["work-2"])

        let atCutoff = day0.addingTimeInterval(HiddenCalendars.orphanRetention)
        let pruned = try #require(hidden.reconciled(with: [home], now: atCutoff))
        #expect(pruned.records.isEmpty)
        #expect(pruned.hiddenIDs(among: [calendar("work-2", "Work"), home]).isEmpty)
    }

    @Test func lastSeenRefreshIsThrottledToOncePerDay() throws {
        let hidden = hiding(work, among: [work, home], now: day0)
        // Within 24 hours, reconciling a present calendar makes no change.
        #expect(hidden.reconciled(with: [work, home], now: day0.addingTimeInterval(86_399)) == nil)
        // After 24 hours, lastSeen refreshes and extends the orphan retention window.
        let day1 = day0.addingTimeInterval(86_400)
        let refreshed = try #require(hidden.reconciled(with: [work, home], now: day1))
        let stillKept = day0.addingTimeInterval(HiddenCalendars.orphanRetention)
        #expect(refreshed.reconciled(with: [home], now: stillKept) == nil)
        let expired = day1.addingTimeInterval(HiddenCalendars.orphanRetention)
        let pruned = try #require(refreshed.reconciled(with: [home], now: expired))
        #expect(pruned.records.isEmpty)
    }

    @Test func migratedOrphanStartsItsThirtyDayWindowOnFirstReconcile() throws {
        try withTestDefaults { defaults in
            old(defaults, ids: ["work-1"], names: [])
            let migrated = HiddenCalendars(defaults: defaults)
            let stamped = try #require(migrated.reconciled(with: [home], now: day0))
            #expect(stamped.reconciled(with: [home], now: day0.addingTimeInterval(29 * 86_400)) == nil)
            let pruned = try #require(stamped.reconciled(with: [home], now: day0.addingTimeInterval(HiddenCalendars.orphanRetention)))
            #expect(pruned.records.isEmpty)
        }
    }

    @Test func theNameKeyKeepsTheFormatEarlierVersionsSaved() {
        #expect(HiddenCalendars.nameKey(account: "iCloud", title: "Work") == "iCloud\u{1F}Work")
    }
}
