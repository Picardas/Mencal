import EventKit
import Foundation
import Testing
@testable import Mencal

@MainActor
@Suite struct CalendarStoreTests {
    /// Waits until `condition` holds (up to `mainActorWaitLimit`), then a little longer, so a
    /// second, unwanted change would show too.
    private func settled(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + mainActorWaitLimit
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(300))
    }

    @Test(arguments: [
        (EKAuthorizationStatus.fullAccess, CalendarStore.Access.granted),
        (.notDetermined, .notDetermined),
        (.writeOnly, .writeOnly),
        (.denied, .denied),
        (.restricted, .restricted),
    ])
    func eachAuthorizationStatusHasItsOwnAccess(status: EKAuthorizationStatus, access: CalendarStore.Access) {
        #expect(CalendarStore.access(for: status) == access)
    }

    @Test func accessFollowsTheAuthorizationStatusWhenRefreshed() {
        withTestDefaults { defaults in
            var status = EKAuthorizationStatus.notDetermined
            let store = CalendarStore(defaults: defaults, center: NotificationCenter()) { status }
            #expect(store.access == .notDetermined)
            status = .denied
            store.refreshAccess()
            #expect(store.access == .denied)
            #expect(store.revision == 1)
            // Unchanged: nothing to bump.
            store.refreshAccess()
            #expect(store.revision == 1)
        }
    }

    @Test func aBurstOfChangesBumpsTheRevisionOnce() async throws {
        try await withTestDefaults { defaults in
            let store = CalendarStore(defaults: defaults, center: NotificationCenter(), changeDebounce: .milliseconds(20))
            store.menuWillOpen()
            store.storeChanged()
            store.storeChanged()
            store.storeChanged()
            try await settled { store.revision > 0 }
            #expect(store.revision == 1)
        }
    }

    @Test func aChangeFromAnyEventStoreIsNoticed() async throws {
        try await withTestDefaults { defaults in
            let center = NotificationCenter()
            let store = CalendarStore(defaults: defaults, center: center, changeDebounce: .milliseconds(20))
            store.menuWillOpen()
            center.post(name: .EKEventStoreChanged, object: EKEventStore())
            try await settled { store.revision > 0 }
            #expect(store.revision == 1)
        }
    }

    @Test func hidingACalendarIsSavedAndBumpsTheRevision() {
        withTestDefaults { defaults in
            let store = CalendarStore(defaults: defaults, center: NotificationCenter())
            let work = CalendarInfo(id: "work", title: "Work", account: "iCloud", color: CGColor(gray: 0, alpha: 1))
            store.setHidden(true, for: work)
            #expect(store.isHidden(work))
            #expect(store.revision == 1)
            #expect(HiddenCalendars(defaults: defaults).ids == ["work"])
        }
    }

    @Test func aReadFinishingAfterTheMenuClosedIsKeptOnlyForToday() {
        let now = Date(timeIntervalSince1970: 1_795_348_800)
        let thisMonth = DateInterval(start: now.addingTimeInterval(-10 * 86_400), duration: 30 * 86_400)
        let nextMonth = DateInterval(start: now.addingTimeInterval(25 * 86_400), duration: 30 * 86_400)
        #expect(CalendarStore.keepsRead(of: nextMonth, now: now, isMenuOpen: true))
        #expect(!CalendarStore.keepsRead(of: nextMonth, now: now, isMenuOpen: false))
        #expect(CalendarStore.keepsRead(of: thisMonth, now: now, isMenuOpen: false))
    }

    @Test func aCalendarHiddenWhileASyncIsReconciledStaysHidden() {
        withTestDefaults { defaults in
            let store = CalendarStore(defaults: defaults, center: NotificationCenter())
            let work = CalendarInfo(id: "work", title: "Work", account: "iCloud", color: CGColor(gray: 0, alpha: 1))
            let home = CalendarInfo(id: "home", title: "Home", account: "iCloud", color: CGColor(gray: 0, alpha: 1))
            store.setHidden(true, for: work)
            // The sync's list was read before Home was hidden; reconciling with it mustn't undo that.
            store.setHidden(true, for: home)
            store.reconcileHidden(with: [work, home])
            #expect(store.isHidden(work) && store.isHidden(home))
            // Work comes back with a new identifier: still hidden, and Home too.
            let newWork = CalendarInfo(id: "work-2", title: "Work", account: "iCloud", color: work.color)
            store.reconcileHidden(with: [newWork, home])
            #expect(store.isHidden(newWork) && store.isHidden(home))
            #expect(HiddenCalendars(defaults: defaults).ids == ["work-2", "home"])
        }
    }

    // MARK: - The reader seam

    @Test func theStoreReadsThroughTheInjectedReader() async {
        await withTestDefaults { defaults in
            let calendar = gregorian("Europe/London")
            let day = DateInterval(start: date(calendar, 2027, 2, 14), end: date(calendar, 2027, 2, 15))
            let meeting = event(date(calendar, 2027, 2, 14, 10), date(calendar, 2027, 2, 14, 11), title: "Meeting")
            let reader = FakeEventReader(events: [meeting])
            let store = CalendarStore(defaults: defaults, center: NotificationCenter(), reader: reader) { .fullAccess }
            store.menuWillOpen()
            #expect(store.cachedEvents(in: day) == nil)
            // Read asynchronously once, then served from what it kept: one read.
            #expect(await store.loadEvents(in: day).map(\.title) == ["Meeting"])
            #expect(store.cachedEvents(in: day)?.map(\.title) == ["Meeting"])
            #expect(await store.loadEvents(in: day).map(\.title) == ["Meeting"])
            #expect(reader.reads == [day])
            // Another interval, also read through the reader.
            let next = DateInterval(start: day.end, duration: 86_400)
            #expect(await store.loadEvents(in: next).isEmpty)
            #expect(reader.reads == [day, next])
        }
    }

    @Test func withoutAccessTheReaderIsNeverAsked() async {
        await withTestDefaults { defaults in
            let reader = FakeEventReader()
            let store = CalendarStore(defaults: defaults, center: NotificationCenter(), reader: reader) { .denied }
            let interval = DateInterval(start: Date(timeIntervalSince1970: 0), duration: 86_400)
            #expect(store.cachedEvents(in: interval) == nil)
            #expect(await store.loadEvents(in: interval).isEmpty)
            await store.loadCalendarList()
            #expect(store.calendarList.isEmpty)
            #expect(reader.reads.isEmpty)
        }
    }

    @Test func accessGrantedLaterResetsOnlyAStoreThatExists() async {
        await withTestDefaults { defaults in
            var status = EKAuthorizationStatus.notDetermined
            let reader = FakeEventReader()
            let store = CalendarStore(defaults: defaults, center: NotificationCenter(), reader: reader) { status }
            // No store yet: nothing to reset.
            status = .fullAccess
            store.refreshAccess()
            await store.awaitPendingReset()
            #expect(store.access == .granted)
            #expect(reader.resets == 0)
            // A store made before access (an opening without it, say) is reset when access comes back.
            status = .denied
            store.refreshAccess()
            reader.createStore()
            status = .fullAccess
            store.refreshAccess()
            await store.awaitPendingReset()
            #expect(reader.resets == 1)
        }
    }

    @Test func hidingOneOfTwoSameNamedCalendarsBumpsTheRevisionAndHidesOnlyIt() async {
        await withTestDefaults { defaults in
            let first = CalendarInfo(id: "work-a", title: "Work", account: "iCloud", color: CGColor(gray: 0, alpha: 1), sourceID: "s1")
            let second = CalendarInfo(id: "work-b", title: "Work", account: "iCloud", color: CGColor(gray: 0, alpha: 1), sourceID: "s2")
            let reader = FakeEventReader(calendars: [first, second])
            let store = CalendarStore(defaults: defaults, center: NotificationCenter(), reader: reader) { .fullAccess }
            await store.loadCalendarList()
            store.setHidden(true, for: first)
            #expect(store.revision == 1)
            #expect(store.isHidden(first) && !store.isHidden(second))
            #expect(store.hiddenIDs(among: [first, second]) == ["work-a"])
        }
    }

    @Test func bulkSetHiddenSavesAndBumpsTheRevisionOnce() async {
        await withTestDefaults { defaults in
            let calendars = listed("Home", "Work", "Personal")
            let reader = FakeEventReader(calendars: calendars)
            let store = granted(defaults, reader)
            await store.loadCalendarList()

            store.setHidden(true, for: [])
            #expect(store.revision == 0)

            store.setHidden(true, for: [calendars[0], calendars[1]])
            #expect(store.revision == 1)
            #expect(store.hiddenIDs(among: calendars) == ["Home", "Work"])
            #expect(HiddenCalendars(defaults: defaults).ids == ["Home", "Work"])

            store.setHidden(false, for: [calendars[0], calendars[1]])
            #expect(store.revision == 2)
            #expect(store.hiddenIDs(among: calendars).isEmpty)
            #expect(HiddenCalendars(defaults: defaults).ids.isEmpty)
        }
    }

    // MARK: - Reading, keeping and releasing

    /// Waits until `condition` holds, up to `mainActorWaitLimit`, for a step that must be reached
    /// before the test goes on.
    private func reached(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + mainActorWaitLimit
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        try #require(condition())
    }

    private let london = gregorian("Europe/London")
    /// A day around the real date, which the store keeps once the menu has closed.
    private var today: DateInterval { Calendar.current.dateInterval(of: .day, for: Date())! }
    /// A day the store doesn't keep once the menu has closed.
    private var farDay: DateInterval { DateInterval(start: date(london, 2031, 6, 2), end: date(london, 2031, 6, 3)) }

    private func granted(_ defaults: UserDefaults, _ reader: FakeEventReader, debounce: Duration = .milliseconds(300)) -> CalendarStore {
        CalendarStore(defaults: defaults, center: NotificationCenter(), changeDebounce: debounce, reader: reader) { .fullAccess }
    }

    private let other = CalendarInfo(id: "other", title: "Other", account: "", color: CGColor(gray: 0, alpha: 1))

    @Test func grantingAccessResetsTheReaderOnce() async {
        await withTestDefaults { defaults in
            var status = EKAuthorizationStatus.denied
            let reader = FakeEventReader()
            reader.createStore()
            let store = CalendarStore(defaults: defaults, center: NotificationCenter(), reader: reader) { status }
            status = .fullAccess
            store.refreshAccess()
            store.refreshAccess()
            await store.awaitPendingReset()
            #expect(reader.resets == 1)
            #expect(store.revision == 1)
        }
    }

    @Test func eventsAreReadOnceAndThenComeFromTheCache() async throws {
        try await withTestDefaults { defaults in
            let reader = FakeEventReader()
            let store = granted(defaults, reader, debounce: .milliseconds(20))
            store.menuWillOpen()
            _ = await store.loadEvents(in: farDay)
            #expect(store.cachedEvents(in: farDay) != nil)
            _ = await store.loadEvents(in: farDay)
            #expect(reader.readCount(of: farDay) == 1)
            // A calendar change empties what was kept: the next read goes to the reader again.
            store.storeChanged()
            try await settled { store.revision > 0 }
            _ = await store.loadEvents(in: farDay)
            #expect(reader.readCount(of: farDay) == 2)
        }
    }

    @Test func aReadOvertakenByAChangeIsNotKept() async throws {
        try await withTestDefaults { defaults in
            let reader = FakeEventReader(events: [event(farDay.start.addingTimeInterval(3_600), farDay.start.addingTimeInterval(7_200))])
            let gate = FakeEventReader.Gate()
            defer { gate.open() }
            let store = granted(defaults, reader)
            store.menuWillOpen()
            reader.hold(at: gate)
            let read = Task { await store.loadEvents(in: farDay) }
            try await reached { gate.arrived == 1 }
            store.setHidden(true, for: other)
            gate.open()
            // The read still answers its caller, but what it read predates the change: not kept.
            #expect(await read.value.count == 1)
            #expect(store.cachedIntervals.isEmpty)
        }
    }

    @Test func aReadFinishingAfterCloseIsKeptOnlyForToday() async throws {
        try await withTestDefaults { defaults in
            let reader = FakeEventReader()
            let gate = FakeEventReader.Gate()
            defer { gate.open() }
            let store = granted(defaults, reader)
            store.menuWillOpen()
            reader.hold(at: gate)
            let far = Task { await store.loadEvents(in: farDay) }
            let near = Task { await store.loadEvents(in: today) }
            try await reached { gate.arrived == 2 }
            store.menuDidClose()
            gate.open()
            _ = await far.value
            _ = await near.value
            #expect(store.cachedIntervals == [today])
        }
    }

    @Test func memoryPressureReleasesEventKitOnlyWhenClosedAndIdle() async throws {
        try await withTestDefaults { defaults in
            let reader = FakeEventReader()
            reader.createStore()
            let store = granted(defaults, reader)

            // Open: the kept events go, EventKit's caches stay.
            store.menuWillOpen()
            _ = await store.loadEvents(in: today)
            store.releaseMemory(critical: true)
            await store.awaitPendingReset()
            #expect(store.cachedIntervals.isEmpty)
            #expect(reader.resets == 0)

            // Closed, but a read running: the same.
            store.menuDidClose()
            let gate = FakeEventReader.Gate()
            defer { gate.open() }
            reader.hold(at: gate)
            let read = Task { await store.loadEvents(in: today) }
            try await reached { gate.arrived == 1 }
            store.releaseMemory(critical: true)
            await store.awaitPendingReset()
            #expect(reader.resets == 0)
            gate.open()
            _ = await read.value

            // Closed and idle: a warning drops the events only; a critical one resets EventKit, once.
            _ = await store.loadEvents(in: today)
            store.releaseMemory(critical: false)
            await store.awaitPendingReset()
            #expect(store.cachedIntervals.isEmpty)
            #expect(reader.resets == 0)
            store.releaseMemory(critical: true)
            await store.awaitPendingReset()
            #expect(reader.resets == 1)
        }
    }

    // MARK: - Changes while closed

    @Test func aChangeWhileClosedReadsNothingUntilTheNextOpening() async throws {
        try await withTestDefaults { defaults in
            let reader = FakeEventReader()
            let store = granted(defaults, reader, debounce: .milliseconds(20))
            _ = await store.loadEvents(in: today)
            store.storeChanged()
            store.storeChanged()
            // Well past the debounce: nothing was bumped, dropped or read.
            try await Task.sleep(for: .milliseconds(200))
            #expect(store.revision == 0)
            #expect(store.hasPendingChange)
            #expect(store.cachedIntervals == [today])
            #expect(reader.calendarListReads == 0)
            #expect(reader.reads.count == 1)
        }
    }

    @Test func theNextOpeningAppliesAPendingChangeOnce() async {
        await withTestDefaults { defaults in
            let store = granted(defaults, FakeEventReader())
            _ = await store.loadEvents(in: today)
            store.storeChanged()
            store.storeChanged()
            store.applyPendingChange()
            #expect(store.revision == 1)
            #expect(store.cachedIntervals.isEmpty)
            store.applyPendingChange()
            #expect(store.revision == 1)
            #expect(!store.hasPendingChange)
        }
    }

    @Test func applyPendingChangeDefersReconcileWithoutCompetingCalendarRead() async throws {
        try await withTestDefaults { defaults in
            let oldWork = CalendarInfo(id: "work-1", title: "Work", account: "iCloud", color: CGColor(gray: 0, alpha: 1))
            let newWork = CalendarInfo(id: "work-2", title: "Work", account: "iCloud", color: oldWork.color)
            var hidden = HiddenCalendars()
            hidden.setHidden(true, calendar: oldWork.identity, among: [oldWork.identity])
            hidden.save(to: defaults)

            let reader = FakeEventReader(calendars: [newWork])
            let store = granted(defaults, reader)
            store.storeChanged()
            store.applyPendingChange()
            // No competing calendar read on opening.
            try await Task.sleep(for: .milliseconds(50))
            #expect(reader.calendarListReads == 0)

            // Deferred reconcile runs at utility priority after loadEvents finishes.
            store.menuWillOpen()
            _ = await store.loadEvents(in: today)
            try await settled { reader.calendarListReads == 1 }
            #expect(reader.calendarListReads == 1)
            #expect(HiddenCalendars(defaults: defaults).ids == ["work-2"])
        }
    }

    @Test func aChangeWhileTheMenuIsOpenIsAppliedAfterTheDebounce() async throws {
        try await withTestDefaults { defaults in
            let store = granted(defaults, FakeEventReader(), debounce: .milliseconds(20))
            store.menuWillOpen()
            store.storeChanged()
            try await settled { store.revision > 0 }
            #expect(store.revision == 1)
            #expect(!store.hasPendingChange)
        }
    }

    @Test func aChangeWhileSettingsShowsIsAppliedAfterTheDebounce() async throws {
        try await withTestDefaults { defaults in
            let store = granted(defaults, FakeEventReader(), debounce: .milliseconds(20))
            store.settingsDidAppear()
            store.storeChanged()
            try await settled { store.revision > 0 }
            #expect(store.revision == 1)
            // Closed again: back to pending.
            store.settingsDidDisappear()
            store.storeChanged()
            #expect(store.hasPendingChange)
        }
    }

    @Test func settingsAppearingAppliesAPendingChange() {
        withTestDefaults { defaults in
            let store = granted(defaults, FakeEventReader())
            store.storeChanged()
            store.settingsDidAppear()
            #expect(store.revision == 1)
            #expect(!store.hasPendingChange)
        }
    }

    @Test func aChangeRightAfterAccessIsGrantedIsntDropped() async throws {
        try await withTestDefaults { defaults in
            var status = EKAuthorizationStatus.denied
            let reader = FakeEventReader()
            reader.createStore()
            let store = CalendarStore(defaults: defaults, center: NotificationCenter(), changeDebounce: .milliseconds(20),
                                      reader: reader) { status }
            store.menuWillOpen()
            status = .fullAccess
            store.refreshAccess()
            await store.awaitPendingReset()
            #expect(reader.resets == 1)
            #expect(store.revision == 1)
            // The notice that follows (access changed, as the SDK says) counts.
            store.storeChanged()
            try await settled { store.revision > 1 }
            #expect(store.revision == 2)
        }
    }

    @Test func aChangeRightAfterACriticalMemoryResetIsntDropped() async {
        await withTestDefaults { defaults in
            let reader = FakeEventReader()
            reader.createStore()
            let store = granted(defaults, reader, debounce: .milliseconds(20))
            store.releaseMemory(critical: true)
            await store.awaitPendingReset()
            #expect(reader.resets == 1)
            store.storeChanged()
            store.menuWillOpen()
            store.applyPendingChange()
            #expect(store.revision == 1)
        }
    }

    @Test func timeZoneChangeInvalidatesCacheWithoutBumpingCalendarsRevision() async {
        await withTestDefaults { defaults in
            let center = NotificationCenter()
            let reader = FakeEventReader()
            let store = CalendarStore(defaults: defaults, center: center, reader: reader) { .fullAccess }
            _ = await store.loadEvents(in: today)
            #expect(store.cachedIntervals == [today])
            let calendarsRevisionBefore = store.calendarsRevision
            let revisionBefore = store.revision

            center.post(name: .NSSystemTimeZoneDidChange, object: nil)
            #expect(store.revision == revisionBefore + 1)
            #expect(store.calendarsRevision == calendarsRevisionBefore)
            #expect(store.cachedIntervals.isEmpty)

            _ = await store.loadEvents(in: today)
            store.timeZoneChanged()
            #expect(store.revision == revisionBefore + 2)
            #expect(store.calendarsRevision == calendarsRevisionBefore)
            #expect(store.cachedIntervals.isEmpty)
        }
    }

    @Test func screenLockClearsCachedEventsWithoutBumpingRevisions() async {
        await withTestDefaults { defaults in
            let distributedCenter = NotificationCenter()
            let reader = FakeEventReader()
            let store = CalendarStore(
                defaults: defaults,
                center: NotificationCenter(),
                distributedCenter: distributedCenter,
                reader: reader
            ) { .fullAccess }
            _ = await store.loadEvents(in: today)
            #expect(store.cachedIntervals == [today])
            #expect(reader.readCount(of: today) == 1)
            let revisionBefore = store.revision
            let calendarsRevisionBefore = store.calendarsRevision

            distributedCenter.post(name: Notification.Name("com.apple.screenIsLocked"), object: nil)
            #expect(store.isScreenLocked)
            #expect(store.cachedIntervals.isEmpty)
            #expect(store.cachedEvents(in: today) == nil)
            #expect(store.revision == revisionBefore)
            #expect(store.calendarsRevision == calendarsRevisionBefore)

            // While locked, loadEvents refuses to read.
            #expect(await store.loadEvents(in: today).isEmpty)
            #expect(reader.readCount(of: today) == 1)

            // Re-loading after unlock reads from the reader again.
            distributedCenter.post(name: CalendarStore.screenUnlockedNotification, object: nil)
            #expect(!store.isScreenLocked)
            _ = await store.loadEvents(in: today)
            #expect(reader.readCount(of: today) == 2)
            #expect(store.cachedIntervals == [today])

            store.screenDidLock()
            #expect(store.isScreenLocked)
            #expect(store.cachedIntervals.isEmpty)
        }
    }

    @Test func liveUpdatesInNextEventModeApplyAfterDebounce() async throws {
        try await withTestDefaults { defaults in
            let store = granted(defaults, FakeEventReader(), debounce: .milliseconds(20))
            store.setLiveUpdatesEnabled(true)
            store.storeChanged()
            try await settled { store.revision > 0 }
            #expect(store.revision == 1)
            #expect(store.calendarsRevision == 1)
            #expect(!store.hasPendingChange)
        }
    }

    @Test func enablingLiveUpdatesFlushesPendingChangeImmediatelyWhenUnlocked() {
        withTestDefaults { defaults in
            let store = granted(defaults, FakeEventReader())
            store.storeChanged()
            #expect(store.hasPendingChange)
            #expect(store.revision == 0)

            store.setLiveUpdatesEnabled(true)
            #expect(!store.hasPendingChange)
            #expect(store.revision == 1)
            #expect(store.calendarsRevision == 1)

            // Idempotent when already enabled.
            store.setLiveUpdatesEnabled(true)
            #expect(store.revision == 1)
        }
    }

    @Test func disablingLiveUpdatesMidDebouncePreservesPendingNotice() async throws {
        try await withTestDefaults { defaults in
            let store = granted(defaults, FakeEventReader(), debounce: .milliseconds(150))
            store.setLiveUpdatesEnabled(true)
            store.storeChanged()
            store.setLiveUpdatesEnabled(false)

            try await Task.sleep(for: .milliseconds(250))
            #expect(store.revision == 0)
            #expect(store.hasPendingChange)

            store.setLiveUpdatesEnabled(true)
            #expect(store.revision == 1)
            #expect(!store.hasPendingChange)
        }
    }

    @Test func screenLockClearsCalendarListAndReloadsSettingsOnUnlock() async throws {
        try await withTestDefaults { defaults in
            let reader = FakeEventReader(calendars: listed("Home", "Work"))
            reader.createStore()
            let store = granted(defaults, reader)

            store.settingsDidAppear()
            await store.loadCalendarList()
            #expect(store.calendarList.map(\.id) == ["Home", "Work"])
            #expect(store.hasLoadedCalendarList)

            store.screenDidLock()
            await store.awaitPendingReset()
            #expect(store.isScreenLocked)
            #expect(store.calendarList.isEmpty)
            #expect(!store.hasLoadedCalendarList)
            #expect(reader.resets == 1)

            // Changes and pending flushes while locked stay pending until unlock.
            store.storeChanged()
            store.applyPendingChange()
            #expect(store.hasPendingChange)
            #expect(store.revision == 0)

            store.screenDidUnlock()
            #expect(!store.isScreenLocked)
            #expect(!store.hasPendingChange)
            #expect(store.revision == 1)
            try await settled { store.hasLoadedCalendarList }
            #expect(store.calendarList.map(\.id) == ["Home", "Work"])
        }
    }

    @Test func screenLockWhileMenuOpenResetsReaderOnMenuClose() async {
        await withTestDefaults { defaults in
            let reader = FakeEventReader()
            reader.createStore()
            let store = granted(defaults, reader)

            store.menuWillOpen()
            _ = await store.loadEvents(in: today)
            #expect(store.cachedIntervals == [today])

            store.screenDidLock()
            await store.awaitPendingReset()
            #expect(store.cachedIntervals.isEmpty)
            #expect(reader.resets == 0)

            store.menuDidClose()
            await store.awaitPendingReset()
            #expect(reader.resets == 1)
        }
    }

    @Test func inFlightLoadEventsIsDroppedOnLockAndResetsIdleReaderWhenFinished() async throws {
        try await withTestDefaults { defaults in
            let reader = FakeEventReader(events: [event(today.start.addingTimeInterval(3_600), today.start.addingTimeInterval(7_200))])
            reader.createStore()
            let gate = FakeEventReader.Gate()
            defer { gate.open() }
            reader.hold(at: gate)

            let store = granted(defaults, reader)
            let load = Task { await store.loadEvents(in: today) }
            try await reached { gate.arrived == 1 }

            store.screenDidLock()
            await store.awaitPendingReset()
            #expect(reader.resets == 0)

            gate.open()
            #expect(await load.value.isEmpty)
            #expect(store.cachedIntervals.isEmpty)
            await store.awaitPendingReset()
            #expect(reader.resets == 1)
        }
    }

    @Test func inFlightLoadCalendarListIsDroppedOnLockEvenIfUnlockedBeforeCompletion() async throws {
        try await withTestDefaults { defaults in
            let reader = FakeEventReader(calendars: listed("Work"))
            let gate = FakeEventReader.Gate()
            defer { gate.open() }
            reader.holdCalendars(at: gate)

            let store = granted(defaults, reader)
            let load = Task { await store.loadCalendarList() }
            try await reached { reader.heldCalendarReads == 1 }

            store.screenDidLock()
            store.screenDidUnlock()
            gate.open()
            await load.value

            #expect(store.calendarList.isEmpty)
            #expect(!store.hasLoadedCalendarList)
        }
    }

    @Test func inFlightLiveApplyChangePreservesPendingChangeWhenLockedMidFlight() async throws {
        try await withTestDefaults { defaults in
            let reader = FakeEventReader(calendars: listed("Work"))
            let gate = FakeEventReader.Gate()
            defer { gate.open() }
            reader.holdCalendars(at: gate)

            let store = granted(defaults, reader, debounce: .milliseconds(10))
            store.setLiveUpdatesEnabled(true)
            store.storeChanged()
            try await reached { reader.heldCalendarReads == 1 }

            store.screenDidLock()
            gate.open()
            try await Task.sleep(for: .milliseconds(50))

            #expect(store.revision == 0)
            #expect(store.hasPendingChange)

            store.screenDidUnlock()
            #expect(store.revision == 1)
            #expect(!store.hasPendingChange)
        }
    }

    @Test func awaitPendingResetSerializesResetsBeforeReads() async throws {
        try await withTestDefaults { defaults in
            var status = EKAuthorizationStatus.denied
            let reader = FakeEventReader(calendars: listed("Work"))
            reader.createStore()
            let gate = FakeEventReader.Gate()
            defer { gate.open() }
            reader.holdResets(at: gate)

            let store = CalendarStore(defaults: defaults, center: NotificationCenter(), reader: reader) { status }
            status = .fullAccess
            store.refreshAccess()
            let listLoad = Task { await store.loadCalendarList() }
            let eventLoad = Task { await store.loadEvents(in: today) }
            try await reached { gate.arrived == 1 }
            #expect(reader.resets == 0)
            #expect(reader.calendarListReads == 0)
            #expect(reader.reads.isEmpty)

            gate.open()
            await store.awaitPendingReset()
            #expect(reader.resets == 1)
            await listLoad.value
            _ = await eventLoad.value
            #expect(reader.calendarListReads == 1)
            #expect(reader.reads == [today])
        }
    }

    // MARK: - Settings' calendar list

    private func listed(_ titles: String...) -> [CalendarInfo] {
        titles.map { CalendarInfo(id: $0, title: $0, account: "iCloud", color: CGColor(gray: 0, alpha: 1)) }
    }

    @Test func theListIsReadOncePerCalendarsRevision() async {
        await withTestDefaults { defaults in
            let reader = FakeEventReader(calendars: listed("Home", "Work"))
            let store = granted(defaults, reader)
            #expect(!store.hasLoadedCalendarList)
            await store.loadCalendarList()
            await store.loadCalendarList()
            #expect(store.calendarList.map(\.id) == ["Home", "Work"])
            #expect(reader.calendarListReads == 1)
            // A change to the calendars: read again, once.
            store.storeChanged()
            store.applyPendingChange()
            await store.loadCalendarList()
            await store.loadCalendarList()
            #expect(reader.calendarListReads == 2)
            #expect(store.hasLoadedCalendarList)
        }
    }

    @Test func aToggleDoesntReloadOrBlankTheList() async {
        await withTestDefaults { defaults in
            let calendars = listed("Home", "Work")
            let reader = FakeEventReader(calendars: calendars)
            let store = granted(defaults, reader)
            await store.loadCalendarList()
            let reads = reader.calendarListReads
            let before = store.calendarsRevision
            store.setHidden(true, for: calendars[0])
            store.setHidden(false, for: calendars[0])
            #expect(store.calendarsRevision == before)
            await store.loadCalendarList()
            // The toggles matched against the loaded list: nothing was read.
            #expect(reader.calendarListReads == reads)
            #expect(store.calendarList.map(\.id) == ["Home", "Work"])
        }
    }

    @Test func readingTheListNeverWaitsOnTheReadersQueue() async throws {
        try await withTestDefaults { defaults in
            let reader = FakeEventReader(calendars: listed("Work"))
            let store = granted(defaults, reader)
            await store.loadCalendarList()
            // A reload is due, and the reader is slow to answer; the list stays readable meanwhile.
            reader.holdCalendars(at: FakeEventReader.Gate())
            store.storeChanged()
            store.applyPendingChange()
            let load = Task { await store.loadCalendarList() }
            try await reached { reader.heldCalendarReads >= 1 }
            #expect(store.calendarList.map(\.id) == ["Work"])
            reader.releaseCalendars()
            await load.value
        }
    }
}
