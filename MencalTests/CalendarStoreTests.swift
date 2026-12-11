import AppKit
import EventKit
import Foundation
import Testing
@testable import Mencal

@MainActor
@Suite struct CalendarStoreTests {
    private let london = gregorian("Europe/London")
    private var today: DateInterval { Calendar.current.dateInterval(of: .day, for: Date())! }
    private var farDay: DateInterval { DateInterval(start: date(london, 2031, 6, 2), end: date(london, 2031, 6, 3)) }
    private let other = CalendarInfo(id: "other", title: "Other", account: "", color: CGColor(gray: 0, alpha: 1))

    private func settled(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + mainActorWaitLimit
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(50))
    }

    private func reached(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + mainActorWaitLimit
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        try #require(condition())
    }

    private func makeStore(
        defaults: UserDefaults,
        center: NotificationCenter = NotificationCenter(),
        distributedCenter: NotificationCenter = NotificationCenter(),
        workspaceCenter: NotificationCenter = NotificationCenter(),
        debounce: Duration = .milliseconds(10),
        reader: FakeEventReader = FakeEventReader(),
        access: @escaping () -> EKAuthorizationStatus = { .fullAccess },
        isSessionLocked: @escaping () -> Bool = { false }
    ) -> CalendarStore {
        CalendarStore(
            defaults: defaults, center: center, distributedCenter: distributedCenter, workspaceCenter: workspaceCenter,
            changeDebounce: debounce, reader: reader, authorizationStatus: access, isSessionLocked: isSessionLocked
        )
    }

    private func listed(_ names: String...) -> [CalendarInfo] {
        names.map { CalendarInfo(id: $0, title: $0, account: "", color: CGColor(gray: 0, alpha: 1)) }
    }

    private func withGranted(
        events: [CalendarEvent] = [],
        calendars: [CalendarInfo] = [],
        createReaderStore: Bool = false,
        debounce: Duration = .milliseconds(10),
        _ body: (UserDefaults, FakeEventReader, CalendarStore) async throws -> Void
    ) async throws {
        try await withTestDefaults { defaults in
            let reader = FakeEventReader(events: events, calendars: calendars)
            if createReaderStore { reader.createStore() }
            let store = makeStore(defaults: defaults, debounce: debounce, reader: reader)
            try await body(defaults, reader, store)
        }
    }

    @Test(arguments: [
        (EKAuthorizationStatus.fullAccess, CalendarStore.Access.granted),
        (.notDetermined, .notDetermined), (.writeOnly, .writeOnly), (.denied, .denied), (.restricted, .restricted),
    ])
    func eachAuthorizationStatusHasItsOwnAccess(status: EKAuthorizationStatus, access: CalendarStore.Access) {
        #expect(CalendarStore.access(for: status) == access)
    }

    @Test func accessFollowsRefreshAndBurstOfChangesBumpsRevisionOnce() async throws {
        try await withTestDefaults { defaults in
            var status = EKAuthorizationStatus.notDetermined
            let store = makeStore(defaults: defaults, access: { status })
            #expect(store.access == .notDetermined)
            status = .denied; store.refreshAccess()
            #expect(store.access == .denied && store.revision == 1)
            store.refreshAccess()
            #expect(store.revision == 1)

            let center = NotificationCenter()
            let burstStore = makeStore(defaults: defaults, center: center)
            burstStore.menuWillOpen()
            burstStore.storeChanged(); burstStore.storeChanged()
            center.post(name: .EKEventStoreChanged, object: EKEventStore())
            try await settled { burstStore.revision > 0 }
            #expect(burstStore.revision == 1)
        }
    }

    @Test func hidingReconcilingAndBulkSetHiddenPersistAndBumpRevisionCorrectly() async throws {
        withTestDefaults { defaults in
            let work = CalendarInfo(id: "work", title: "Work", account: "iCloud", color: CGColor(gray: 0, alpha: 1))
            let home = CalendarInfo(id: "home", title: "Home", account: "iCloud", color: work.color)
            let store = makeStore(defaults: defaults)
            store.setHidden(true, for: work)
            #expect(store.hiddenIDs(among: [work]) == ["work"] && store.revision == 1 && HiddenCalendars(defaults: defaults).ids == ["work"])

            store.setHidden(true, for: home)
            store.reconcileHidden(with: [work, home])
            #expect(store.hiddenIDs(among: [work, home]) == ["work", "home"])
            let newWork = CalendarInfo(id: "work-2", title: "Work", account: "iCloud", color: work.color)
            store.reconcileHidden(with: [newWork, home])
            #expect(store.hiddenIDs(among: [newWork, home]) == ["work-2", "home"] && HiddenCalendars(defaults: defaults).ids == ["work-2", "home"])
        }

        await withTestDefaults { defaults in
            let first = CalendarInfo(id: "work-a", title: "Work", account: "iCloud", color: CGColor(gray: 0, alpha: 1), sourceID: "s1")
            let second = CalendarInfo(id: "work-b", title: "Work", account: "iCloud", color: first.color, sourceID: "s2")
            let store = makeStore(defaults: defaults, reader: FakeEventReader(calendars: [first, second]))
            await store.loadCalendarList()
            store.setHidden(true, for: first)
            #expect(store.revision == 1 && store.hiddenIDs(among: [first, second]) == ["work-a"])
        }

        try await withGranted(calendars: listed("Home", "Work", "Personal")) { defaults, _, store in
            await store.loadCalendarList()
            store.setHidden(true, for: [])
            #expect(store.revision == 0)
            let batch = Array(store.calendarList.prefix(2))
            store.setHidden(true, for: batch)
            #expect(store.revision == 1 && HiddenCalendars(defaults: defaults).ids == ["Home", "Work"])
            store.setHidden(false, for: batch)
            #expect(store.revision == 2 && HiddenCalendars(defaults: defaults).ids.isEmpty)
        }
    }

    @Test func readPolicyAndReaderIsolationAndLateAccessGrantResetOnce() async {
        let now = Date(timeIntervalSince1970: 1_795_348_800)
        let thisMonth = DateInterval(start: now.addingTimeInterval(-10 * 86_400), duration: 30 * 86_400)
        let nextMonth = DateInterval(start: now.addingTimeInterval(25 * 86_400), duration: 30 * 86_400)
        #expect(CalendarStore.keepsRead(of: nextMonth, now: now, isMenuOpen: true))
        #expect(!CalendarStore.keepsRead(of: nextMonth, now: now, isMenuOpen: false))
        #expect(CalendarStore.keepsRead(of: thisMonth, now: now, isMenuOpen: false))

        await withTestDefaults { defaults in
            let day = DateInterval(start: date(london, 2027, 2, 14), end: date(london, 2027, 2, 15))
            let meeting = event(date(london, 2027, 2, 14, 10), date(london, 2027, 2, 14, 11), title: "Meeting")
            let reader = FakeEventReader(events: [meeting])
            let store = makeStore(defaults: defaults, reader: reader)
            store.menuWillOpen()
            #expect(await store.loadEvents(in: day).map(\.title) == ["Meeting"])
            #expect(await store.loadEvents(in: day).map(\.title) == ["Meeting"] && reader.reads.count == 1)

            let deniedReader = FakeEventReader()
            let denied = makeStore(defaults: defaults, reader: deniedReader, access: { .denied })
            #expect(await denied.loadEvents(in: day).isEmpty && deniedReader.reads.isEmpty)

            var status = EKAuthorizationStatus.notDetermined
            let resetReader = FakeEventReader()
            let gated = makeStore(defaults: defaults, reader: resetReader, access: { status })
            status = .fullAccess
            gated.refreshAccess()
            await gated.awaitPendingReset()
            #expect(resetReader.resets == 0)
            resetReader.createStore()
            status = .denied; gated.refreshAccess(); status = .fullAccess; gated.refreshAccess()
            gated.refreshAccess()
            await gated.awaitPendingReset()
            #expect(resetReader.resets == 1)
        }
    }

    @Test func cachingOvertakenReadsCloseRetentionAndMemoryPressure() async throws {
        try await withGranted(events: [event(farDay.start.addingTimeInterval(3_600), farDay.start.addingTimeInterval(7_200))], createReaderStore: true) { _, reader, store in
            store.menuWillOpen()
            _ = await store.loadEvents(in: farDay)
            _ = await store.loadEvents(in: farDay)
            #expect(store.cachedEvents(in: farDay) != nil && reader.readCount(of: farDay) == 1)
            store.storeChanged()
            try await settled { store.revision > 0 }
            _ = await store.loadEvents(in: farDay)
            #expect(reader.readCount(of: farDay) == 2)

            // Overtaken read answers caller without polluting cache.
            store.releaseMemory(critical: false)
            let gate = FakeEventReader.Gate(); defer { gate.open() }
            reader.hold(at: gate)
            let overtaken = Task { await store.loadEvents(in: farDay) }
            try await reached { gate.arrived == 1 }
            store.setHidden(true, for: other)
            gate.open()
            #expect(await overtaken.value.count == 1 && store.cachedIntervals.isEmpty)

            // Finishing after close keeps only today; memory pressure resets EventKit only when closed and idle.
            let closeGate = FakeEventReader.Gate(); defer { closeGate.open() }
            reader.hold(at: closeGate)
            let far = Task { await store.loadEvents(in: farDay) }
            let near = Task { await store.loadEvents(in: today) }
            try await reached { closeGate.arrived == 2 }
            store.menuDidClose(); closeGate.open()
            _ = await far.value; _ = await near.value
            #expect(store.cachedIntervals == [today])

            store.menuWillOpen()
            store.releaseMemory(critical: true); await store.awaitPendingReset()
            #expect(store.cachedIntervals.isEmpty && reader.resets == 0)
            store.menuDidClose()
            let pressureGate = FakeEventReader.Gate(); defer { pressureGate.open() }
            reader.hold(at: pressureGate)
            let inFlight = Task { await store.loadEvents(in: today) }
            try await reached { pressureGate.arrived == 1 }
            store.releaseMemory(critical: true); await store.awaitPendingReset(); #expect(reader.resets == 0)
            pressureGate.open(); _ = await inFlight.value

            _ = await store.loadEvents(in: today)
            store.releaseMemory(critical: false); await store.awaitPendingReset(); #expect(store.cachedIntervals.isEmpty && reader.resets == 0)
            _ = await store.loadEvents(in: today)
            store.releaseMemory(critical: true); await store.awaitPendingReset(); #expect(store.cachedIntervals.isEmpty && reader.resets == 1)
        }
    }

    @Test func changesWhileClosedOpenSettingsDeferredReconcileAndAfterReset() async throws {
        try await withGranted { _, reader, store in
            _ = await store.loadEvents(in: today)
            store.storeChanged(); store.storeChanged()
            try await Task.sleep(for: .milliseconds(40))
            #expect(store.revision == 0 && store.hasPendingChange && store.cachedIntervals == [today] && reader.reads.count == 1)

            store.applyPendingChange()
            #expect(store.revision == 1 && store.cachedIntervals.isEmpty && !store.hasPendingChange)
            store.applyPendingChange()
            #expect(store.revision == 1)

            store.menuWillOpen(); store.storeChanged()
            try await settled { store.revision > 1 }
            #expect(store.revision == 2 && !store.hasPendingChange)

            store.menuDidClose()
            store.settingsDidAppear(); store.storeChanged()
            try await settled { store.revision > 2 }
            #expect(store.revision == 3)
            store.settingsDidDisappear(); store.storeChanged()
            #expect(store.hasPendingChange)
            store.settingsDidAppear()
            #expect(store.revision == 4 && !store.hasPendingChange)
        }

        // Deferred orphan reconcile runs after loadEvents without competing on opening.
        try await withTestDefaults { defaults in
            let oldWork = CalendarInfo(id: "work-1", title: "Work", account: "iCloud", color: CGColor(gray: 0, alpha: 1))
            let newWork = CalendarInfo(id: "work-2", title: "Work", account: "iCloud", color: oldWork.color)
            var hidden = HiddenCalendars(); hidden.setHidden(true, calendar: oldWork.identity, among: [oldWork.identity]); hidden.save(to: defaults)
            let reader = FakeEventReader(calendars: [newWork])
            let store = makeStore(defaults: defaults, reader: reader)
            store.storeChanged(); store.applyPendingChange()
            try await Task.sleep(for: .milliseconds(25))
            #expect(reader.calendarListReads == 0)
            store.menuWillOpen(); _ = await store.loadEvents(in: today)
            try await settled { reader.calendarListReads == 1 }
            #expect(HiddenCalendars(defaults: defaults).ids == ["work-2"])
        }

        // Changes right after access grant or critical memory reset are never dropped.
        try await withTestDefaults { defaults in
            var status = EKAuthorizationStatus.denied
            let reader = FakeEventReader(); reader.createStore()
            let store = makeStore(defaults: defaults, reader: reader, access: { status })
            store.menuWillOpen(); status = .fullAccess; store.refreshAccess()
            await store.awaitPendingReset()
            #expect(reader.resets == 1 && store.revision == 1)
            store.storeChanged()
            try await settled { store.revision > 1 }
            #expect(store.revision == 2)

            store.menuDidClose()
            store.releaseMemory(critical: true); await store.awaitPendingReset()
            #expect(reader.resets == 2)
            store.storeChanged(); store.menuWillOpen(); store.applyPendingChange()
            #expect(store.revision == 3)
        }
    }

    @Test func timeZoneChangeAndLiveUpdatesInNextEventMode() async throws {
        try await withTestDefaults { defaults in
            let center = NotificationCenter()
            let store = makeStore(defaults: defaults, center: center)
            _ = await store.loadEvents(in: today)
            let calRev = store.calendarsRevision, rev = store.revision
            center.post(name: .NSSystemTimeZoneDidChange, object: nil)
            #expect(store.revision == rev + 1 && store.calendarsRevision == calRev && store.cachedIntervals.isEmpty)

            store.setLiveUpdatesEnabled(true); store.storeChanged()
            try await settled { store.revision > rev + 1 }
            #expect(store.calendarsRevision == calRev + 1 && !store.hasPendingChange)

            store.setLiveUpdatesEnabled(false)
            store.storeChanged()
            store.setLiveUpdatesEnabled(true)
            #expect(!store.hasPendingChange && store.revision == rev + 3)

            let slowStore = makeStore(defaults: defaults, debounce: .milliseconds(30))
            slowStore.setLiveUpdatesEnabled(true); slowStore.storeChanged(); slowStore.setLiveUpdatesEnabled(false)
            try await Task.sleep(for: .milliseconds(60))
            #expect(slowStore.revision == 0 && slowStore.hasPendingChange)
            slowStore.setLiveUpdatesEnabled(true)
            #expect(slowStore.revision == 1 && !slowStore.hasPendingChange)
        }
    }

    @Test func screenLockSessionSleepAndInFlightGuards() async throws {
        try await withTestDefaults { defaults in
            let distributedCenter = NotificationCenter(), workspaceCenter = NotificationCenter()
            var sessionLocked = false
            let reader = FakeEventReader(calendars: listed("Home", "Work")); reader.createStore()
            let store = makeStore(defaults: defaults, distributedCenter: distributedCenter, workspaceCenter: workspaceCenter, reader: reader, isSessionLocked: { sessionLocked })

            _ = await store.loadEvents(in: today)
            store.settingsDidAppear(); await store.loadCalendarList()
            #expect(store.cachedIntervals == [today] && store.calendarList.map(\.id) == ["Home", "Work"])

            // Sleep updates isAsleep independently without locking or clearing cache.
            workspaceCenter.post(name: NSWorkspace.screensDidSleepNotification, object: nil); await Task.yield()
            workspaceCenter.post(name: NSWorkspace.willSleepNotification, object: nil); await Task.yield()
            workspaceCenter.post(name: NSWorkspace.screensDidWakeNotification, object: nil); await Task.yield()
            #expect(store.isAsleep && !store.isScreenLocked && store.cachedIntervals == [today])
            workspaceCenter.post(name: NSWorkspace.didWakeNotification, object: nil); await Task.yield()
            #expect(!store.isAsleep && store.cachedIntervals == [today])

            // Screen lock & console switch clear cache and calendar list; spoofed unlock while sessionLocked stays locked.
            sessionLocked = true
            distributedCenter.post(name: Notification.Name("com.apple.screenIsLocked"), object: nil)
            await store.awaitPendingReset()
            #expect(store.isScreenLocked && store.cachedIntervals.isEmpty && store.calendarList.isEmpty && !store.hasLoadedCalendarList && reader.resets == 1)
            #expect(await store.loadEvents(in: today).isEmpty)

            store.storeChanged(); store.applyPendingChange()
            #expect(store.hasPendingChange && store.revision == 0)

            distributedCenter.post(name: CalendarStore.screenUnlockedNotification, object: nil)
            workspaceCenter.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
            await Task.yield()
            #expect(store.isScreenLocked)

            sessionLocked = false
            workspaceCenter.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
            try await settled { store.hasLoadedCalendarList }
            #expect(!store.isScreenLocked && !store.hasPendingChange && store.revision == 1 && store.calendarList.map(\.id) == ["Home", "Work"])

            workspaceCenter.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil); await Task.yield()
            #expect(store.isScreenLocked && store.cachedIntervals.isEmpty)
            store.screenDidUnlock()
        }

        // Lock while menu open defers reset; lock drops in-flight loadEvents/loadCalendarList/liveApplyChange.
        try await withGranted(events: [event(today.start.addingTimeInterval(3_600), today.start.addingTimeInterval(7_200))], calendars: listed("Work"), createReaderStore: true) { _, reader, store in
            store.menuWillOpen(); _ = await store.loadEvents(in: today)
            store.screenDidLock(); await store.awaitPendingReset()
            #expect(reader.resets == 0)
            store.menuDidClose(); await store.awaitPendingReset()
            #expect(reader.resets == 1)
            store.screenDidUnlock()

            let gate = FakeEventReader.Gate(); defer { gate.open() }
            reader.hold(at: gate)
            let load = Task { await store.loadEvents(in: today) }
            try await reached { gate.arrived == 1 }
            store.screenDidLock(); await store.awaitPendingReset(); #expect(reader.resets == 1)
            gate.open()
            #expect(await load.value.isEmpty && store.cachedIntervals.isEmpty)
            await store.awaitPendingReset(); #expect(reader.resets == 2)
            store.screenDidUnlock()

            reader.holdCalendars(at: gate)
            let listLoad = Task { await store.loadCalendarList() }
            try await reached { reader.heldCalendarReads == 1 }
            store.screenDidLock(); store.screenDidUnlock(); gate.open(); await listLoad.value
            #expect(store.calendarList.isEmpty && !store.hasLoadedCalendarList)

            reader.holdCalendars(at: gate)
            store.setLiveUpdatesEnabled(true); store.storeChanged()
            try await reached { reader.heldCalendarReads == 1 }
            store.screenDidLock(); gate.open()
            try await Task.sleep(for: .milliseconds(40))
            #expect(store.revision == 0 && store.hasPendingChange)
            store.screenDidUnlock()
            #expect(store.revision == 1 && !store.hasPendingChange)
        }
    }

    @Test func awaitPendingResetAndCalendarListCachingAndToggleReuse() async throws {
        try await withTestDefaults { defaults in
            var status = EKAuthorizationStatus.denied
            let reader = FakeEventReader(calendars: listed("Work")); reader.createStore()
            let gate = FakeEventReader.Gate(); defer { gate.open() }
            reader.holdResets(at: gate)
            let store = makeStore(defaults: defaults, reader: reader, access: { status })
            status = .fullAccess; store.refreshAccess()
            let listLoad = Task { await store.loadCalendarList() }
            let eventLoad = Task { await store.loadEvents(in: today) }
            try await reached { gate.arrived == 1 }
            #expect(reader.resets == 0 && reader.calendarListReads == 0 && reader.reads.isEmpty)
            gate.open(); await store.awaitPendingReset()
            await listLoad.value; _ = await eventLoad.value
            #expect(reader.resets == 1 && reader.calendarListReads == 1 && reader.reads == [today])
        }

        try await withGranted(calendars: listed("Home", "Work")) { _, reader, store in
            await store.loadCalendarList(); await store.loadCalendarList()
            #expect(reader.calendarListReads == 1 && store.calendarList.map(\.id) == ["Home", "Work"])
            store.setHidden(true, for: store.calendarList[1])
            await store.loadCalendarList()
            #expect(reader.calendarListReads == 1 && store.calendarList.map(\.id) == ["Home", "Work"])

            reader.holdCalendars(at: FakeEventReader.Gate())
            store.storeChanged(); store.applyPendingChange()
            let reload = Task { await store.loadCalendarList() }
            try await reached { reader.heldCalendarReads >= 1 }
            #expect(store.calendarList.map(\.id) == ["Home", "Work"])
            reader.releaseCalendars(); await reload.value
        }
    }
}
