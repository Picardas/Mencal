import AppKit
import CoreGraphics
import EventKit
import Foundation
import Observation
import os

/// Read-only calendar store backed by `EventReader`, returning value copies (`CalendarInfo`,
/// `CalendarEvent`) so Mencal never modifies EventKit data.
///
/// Reads on demand and caches until changed; syncs while closed only mark `hasPendingChange`, while
/// live syncs debounce bursts before bumping `revision`. `EKEventStoreChangedNotification` is never
/// dropped (it is also posted on access changes, and none is documented for `-reset`).
@Observable
final class CalendarStore {
    enum Access: Equatable {
        case notDetermined
        case granted
        /// "Add Events Only": Mencal can't read events with it.
        case writeOnly
        case denied
        /// Managed by an administrator or Screen Time; the user can't change it.
        case restricted
    }

    private(set) var access: Access
    /// Bumped when calendar data, access or the set of hidden calendars changes.
    private(set) var revision = 0 {
        didSet { cache.removeAll() }
    }

    private var hidden: HiddenCalendars

    /// Bumped when the calendars themselves may have changed: a store change, or access. Not by
    /// hiding or showing one, so Settings' list isn't read again (or blanked) on a toggle.
    private(set) var calendarsRevision = 0
    private(set) var calendarList: [CalendarInfo] = []
    private var calendarListRevision: Int?
    var hasLoadedCalendarList: Bool { calendarListRevision != nil }
    private(set) var isScreenLocked = false
    private var isDisplayAsleep = false
    private var isSystemAsleep = false
    var isAsleep: Bool { isDisplayAsleep || isSystemAsleep }

    @ObservationIgnored private let reader: any EventReading
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let distributedCenter: NotificationCenter
    @ObservationIgnored private let workspaceCenter: NotificationCenter
    @ObservationIgnored private let isSessionLocked: () -> Bool
    @ObservationIgnored private var cache = EventCache()
    @ObservationIgnored private var cachedHiddenIDs: (identities: [CalendarIdentity], ids: Set<String>)?
    @ObservationIgnored private var storeObservation: NotificationCenter.ObservationToken?
    @ObservationIgnored private var timeZoneObservation: NotificationCenter.ObservationToken?
    @ObservationIgnored private var distributedObservers: [any NSObjectProtocol] = []
    @ObservationIgnored private var workspaceObservers: [any NSObjectProtocol] = []
    /// Debounce window so a sync burst bumps `revision` once.
    @ObservationIgnored private let changeDebounce: Duration
    @ObservationIgnored private var pendingChange: Task<Void, Never>?
    @ObservationIgnored private var pendingReset: Task<Void, Never>?
    @ObservationIgnored private var reconcileTask: Task<Void, Never>?
    @ObservationIgnored private var isMenuOpen = false
    @ObservationIgnored private var isMenuBarLive = false
    @ObservationIgnored private var settingsShown = 0
    @ObservationIgnored private(set) var hasPendingChange = false
    @ObservationIgnored private var needsHiddenReconcile = false
    @ObservationIgnored private var readsInProgress = 0
    @ObservationIgnored private var lockGeneration = 0
    @ObservationIgnored private let authorizationStatus: () -> EKAuthorizationStatus

    private static let log = Logger(category: "CalendarStore")
    nonisolated static let screenLockedNotification = Notification.Name("com.apple.screenIsLocked")
    nonisolated static let screenUnlockedNotification = Notification.Name("com.apple.screenIsUnlocked")

    private var shouldApplyChangesLive: Bool {
        !isScreenLocked && !isAsleep && (isMenuOpen || settingsShown > 0 || isMenuBarLive)
    }

    nonisolated static func currentSessionLocked() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (session["CGSSessionScreenIsLocked"] as? Bool) == true
    }

    /// The defaults, notification centers, wait, reader and authorization status are parameters so
    /// tests can isolate them (a view test passes `{ .denied }`, or `{ .fullAccess }` with a fake
    /// reader, so it never reads a real calendar).
    init(
        defaults: UserDefaults = .standard,
        center: NotificationCenter = .default,
        distributedCenter: NotificationCenter = DistributedNotificationCenter.default(),
        workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        changeDebounce: Duration = .milliseconds(300),
        reader: any EventReading = EventReader(),
        authorizationStatus: @escaping () -> EKAuthorizationStatus = { EKEventStore.authorizationStatus(for: .event) },
        isSessionLocked: @escaping () -> Bool = { CalendarStore.currentSessionLocked() }
    ) {
        self.defaults = defaults
        self.distributedCenter = distributedCenter
        self.workspaceCenter = workspaceCenter
        self.isSessionLocked = isSessionLocked
        self.reader = reader
        self.changeDebounce = changeDebounce
        self.authorizationStatus = authorizationStatus
        hidden = HiddenCalendars(defaults: defaults)
        access = Self.access(for: authorizationStatus())
        isScreenLocked = isSessionLocked()
        // Every store in the process: only the reader's exists, and it may not be created yet.
        storeObservation = center.addObserver(of: EKEventStore.self, for: .changed) { [weak self] _ in
            self?.storeChanged()
        }
        timeZoneObservation = center.addObserver(of: TimeZone.self, for: .systemTimeZoneDidChange) { [weak self] _ in
            self?.timeZoneChanged()
        }

        func observe(
            _ targetCenter: NotificationCenter,
            name: Notification.Name,
            handler: @escaping @MainActor (CalendarStore) -> Void
        ) -> any NSObjectProtocol {
            targetCenter.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                if Thread.isMainThread {
                    MainActor.assumeIsolated {
                        if let self { handler(self) }
                    }
                } else {
                    Task { @MainActor [weak self] in
                        if let self { handler(self) }
                    }
                }
            }
        }

        distributedObservers = [
            observe(distributedCenter, name: Self.screenLockedNotification) { $0.screenDidLock() },
            observe(distributedCenter, name: Self.screenUnlockedNotification) { $0.screenDidUnlock() },
        ]
        workspaceObservers = [
            observe(workspaceCenter, name: NSWorkspace.screensDidSleepNotification) { $0.displayDidSleep() },
            observe(workspaceCenter, name: NSWorkspace.screensDidWakeNotification) { $0.displayDidWake() },
            observe(workspaceCenter, name: NSWorkspace.willSleepNotification) { $0.systemWillSleep() },
            observe(workspaceCenter, name: NSWorkspace.didWakeNotification) { $0.systemDidWake() },
            observe(workspaceCenter, name: NSWorkspace.sessionDidResignActiveNotification) { $0.screenDidLock() },
            observe(workspaceCenter, name: NSWorkspace.sessionDidBecomeActiveNotification) { $0.screenDidUnlock() },
        ]
    }

    isolated deinit {
        pendingChange?.cancel()
        reconcileTask?.cancel()
        for observer in distributedObservers {
            distributedCenter.removeObserver(observer)
        }
        for observer in workspaceObservers {
            workspaceCenter.removeObserver(observer)
        }
    }

    func requestAccess() {
        Task {
            do {
                _ = try await reader.requestFullAccess()
            } catch {
                let error = error as NSError
                Self.log.error("Calendar access request failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            }
            refreshAccess()
        }
    }

    /// Picks up changes made in System Settings › Privacy & Security.
    func refreshAccess() {
        let newAccess = Self.access(for: authorizationStatus())
        guard newAccess != access else { return }
        access = newAccess
        if access == .granted { resetReader() }
        calendarsRevision += 1
        revision += 1
    }

    nonisolated static func access(for status: EKAuthorizationStatus) -> Access {
        switch status {
        case .fullAccess: .granted
        case .notDetermined: .notDetermined
        case .writeOnly: .writeOnly
        case .restricted: .restricted
        case .denied: .denied
        @unknown default: .denied
        }
    }

    /// Enables or disables live change updates (for example, while Next-event mode is shown in
    /// the menu bar). Enabling flushes any pending change immediately when unlocked; disabling
    /// preserves any in-flight debounced change notice as pending.
    func setLiveUpdatesEnabled(_ enabled: Bool) {
        guard enabled != isMenuBarLive else { return }
        isMenuBarLive = enabled
        if enabled {
            if !isScreenLocked && !isAsleep {
                applyPendingChange()
            }
        } else if !shouldApplyChangesLive, let pendingChange {
            pendingChange.cancel()
            self.pendingChange = nil
            hasPendingChange = true
        }
    }

    /// A calendar change. While nothing shows, it's only remembered (`applyPendingChange`); while the
    /// menu, the Calendar pane, or live menu bar updates show, it's waited out, so a sync's burst
    /// bumps `revision` once.
    func storeChanged() {
        guard shouldApplyChangesLive else {
            pendingChange?.cancel()
            pendingChange = nil
            hasPendingChange = true
            return
        }
        pendingChange?.cancel()
        pendingChange = Task { [weak self, changeDebounce] in
            do { try await Task.sleep(for: changeDebounce) } catch { return }
            await self?.applyChange()
        }
    }

    /// Applies a change that arrived while nothing showed: bumps the revisions now (which drops
    /// cached events) and defers hidden-calendar reconciliation until `loadCalendarList()` or after
    /// `loadEvents(in:)` finishes, so opening doesn't compete with a calendar-list read.
    func applyPendingChange() {
        guard hasPendingChange, !isScreenLocked else { return }
        hasPendingChange = false
        reconcileTask?.cancel()
        reconcileTask = nil
        calendarsRevision += 1
        revision += 1
        needsHiddenReconcile = (access == .granted)
    }

    /// Drops cached events when the system time zone changes without re-reading the calendar list.
    func timeZoneChanged() {
        revision += 1
    }

    /// Drops cached events, calendar list, and idle EventKit caches when the screen locks so
    /// private calendar data isn't retained while locked.
    func screenDidLock() {
        isScreenLocked = true
        lockGeneration &+= 1
        cache.removeAll()
        cachedHiddenIDs = nil
        calendarList = []
        calendarListRevision = nil
        reconcileTask?.cancel()
        reconcileTask = nil
        if let pendingChange {
            pendingChange.cancel()
            self.pendingChange = nil
            hasPendingChange = true
        }
        if !isMenuOpen, readsInProgress == 0 {
            resetReader()
        }
    }

    /// Resumes live updates and reloads Settings' calendar list (if shown) when the screen unlocks.
    func screenDidUnlock() {
        guard isScreenLocked, !isSessionLocked() else { return }
        isScreenLocked = false
        if hasPendingChange && shouldApplyChangesLive {
            applyPendingChange()
        }
        if settingsShown > 0 && calendarListRevision == nil && !isAsleep {
            Task { [weak self] in
                await self?.loadCalendarList()
            }
        }
    }

    func displayDidSleep() {
        isDisplayAsleep = true
        pauseForSleep()
    }

    func displayDidWake() {
        isDisplayAsleep = false
        resumeFromSleepIfAwake()
    }

    func systemWillSleep() {
        isSystemAsleep = true
        pauseForSleep()
    }

    func systemDidWake() {
        isSystemAsleep = false
        resumeFromSleepIfAwake()
    }

    private func pauseForSleep() {
        if let pendingChange {
            pendingChange.cancel()
            self.pendingChange = nil
            hasPendingChange = true
        }
    }

    private func resumeFromSleepIfAwake() {
        guard !isAsleep, !isScreenLocked else { return }
        if hasPendingChange && shouldApplyChangesLive {
            applyPendingChange()
        }
    }

    /// The Calendar pane of Settings appeared: changes are applied while it shows.
    func settingsDidAppear() {
        settingsShown += 1
        applyPendingChange()
    }

    func settingsDidDisappear() {
        settingsShown = max(0, settingsShown - 1)
    }

    private func applyChange() async {
        guard !Task.isCancelled else { return }
        pendingChange = nil
        guard !isScreenLocked else {
            hasPendingChange = true
            return
        }
        await pendingReset?.value
        guard !Task.isCancelled else { return }
        guard !isScreenLocked else {
            hasPendingChange = true
            return
        }
        reconcileTask?.cancel()
        reconcileTask = nil
        needsHiddenReconcile = false
        if access == .granted {
            // The list first: a calendar hidden while it's read is then part of what's reconciled.
            let calendars = await reader.calendars()
            guard !Task.isCancelled else { return }
            guard !isScreenLocked else {
                hasPendingChange = true
                return
            }
            reconcileHidden(with: calendars)
        }
        calendarsRevision += 1
        revision += 1
    }

    /// After a sync, with the calendars as they are now (see `HiddenCalendars.reconciled`).
    func reconcileHidden(with calendars: [CalendarInfo]) {
        guard let updated = hidden.reconciled(with: calendars.map(\.identity)) else { return }
        hidden = updated
        cachedHiddenIDs = nil
        hidden.save(to: defaults)
    }

    private func scheduleDeferredReconcileIfNeeded() {
        guard needsHiddenReconcile, access == .granted, reconcileTask == nil else { return }
        reconcileTask = Task(priority: .utility) { [weak self] in
            await self?.runDeferredReconcile()
        }
    }

    private func runDeferredReconcile() async {
        await pendingReset?.value
        guard !Task.isCancelled, !isScreenLocked, needsHiddenReconcile, access == .granted else {
            if !Task.isCancelled { reconcileTask = nil }
            return
        }
        let calendars = await reader.calendars()
        guard !Task.isCancelled, !isScreenLocked else { return }
        if needsHiddenReconcile, access == .granted {
            needsHiddenReconcile = false
            reconcileHidden(with: calendars)
        }
        reconcileTask = nil
    }

    /// Resets the reader's store, if there is one, serialized with any earlier reset. A notice
    /// that follows isn't swallowed: the SDK documents none for a reset, and one after an access
    /// change is real.
    private func resetReader() {
        let previous = pendingReset
        let reader = reader
        pendingReset = Task {
            await previous?.value
            _ = await reader.resetIfCreated()
        }
    }

    func awaitPendingReset() async {
        await pendingReset?.value
    }

    // MARK: - Menu and memory

    func menuWillOpen() {
        isMenuOpen = true
    }

    /// While closed, only the grid the next opening shows is kept (or nothing while screen-locked).
    func menuDidClose() {
        isMenuOpen = false
        if isScreenLocked {
            cache.removeAll()
            if readsInProgress == 0 {
                resetReader()
            }
            return
        }
        cache.trim(keepingIntervalsContaining: Date())
    }

    /// Under memory pressure: drop every kept event; when critical, also let EventKit release
    /// its own caches, unless the menu is open or a read is running.
    func releaseMemory(critical: Bool) {
        cache.removeAll()
        guard critical, !isMenuOpen, readsInProgress == 0 else { return }
        resetReader()
    }

    var cachedIntervals: [DateInterval] { cache.intervals }

    // MARK: - Calendars

    /// Loads Settings' calendar list for the current calendars revision, off the main thread, once
    /// per revision (Settings runs it as `.task(id: calendarsRevision)`). The previous list stays
    /// visible meanwhile; a load overtaken by a newer revision is dropped.
    func loadCalendarList() async {
        guard !isScreenLocked else { return }
        let lockGen = lockGeneration
        readsInProgress += 1
        defer {
            readsInProgress -= 1
            if isScreenLocked, !isMenuOpen, readsInProgress == 0 {
                resetReader()
            }
        }
        await pendingReset?.value
        guard !Task.isCancelled, !isScreenLocked, lockGeneration == lockGen else { return }
        let revision = calendarsRevision
        guard calendarListRevision != revision else { return }
        guard access == .granted else {
            calendarList = []
            calendarListRevision = revision
            return
        }
        let list = await reader.calendars()
        guard !Task.isCancelled, !isScreenLocked, lockGeneration == lockGen, revision == calendarsRevision else { return }
        calendarList = list
        calendarListRevision = revision
        if needsHiddenReconcile {
            needsHiddenReconcile = false
            reconcileHidden(with: list)
        }
    }

    /// Which of `calendars` are hidden now (Settings reads the list once and asks once).
    func hiddenIDs(among calendars: [CalendarInfo]) -> Set<String> {
        if let cachedHiddenIDs,
           cachedHiddenIDs.identities.count == calendars.count,
           zip(cachedHiddenIDs.identities, calendars).allSatisfy({ $0 == $1.identity }) {
            return cachedHiddenIDs.ids
        }
        let identities = calendars.map(\.identity)
        let ids = hidden.hiddenIDs(among: identities)
        cachedHiddenIDs = (identities, ids)
        return ids
    }

    func setHidden(_ isHidden: Bool, for calendar: CalendarInfo) {
        setHidden(isHidden, for: [calendar])
    }

    func setHidden(_ isHidden: Bool, for calendars: [CalendarInfo]) {
        guard !calendars.isEmpty else { return }
        let identities = currentIdentities(including: calendars)
        for calendar in calendars {
            hidden.setHidden(isHidden, calendar: calendar.identity, among: identities)
        }
        cachedHiddenIDs = nil
        hidden.save(to: defaults)
        revision += 1
    }

    /// The calendars there are now, as `HiddenCalendars` matches them, using Settings' loaded list
    /// with `calendars` included.
    private func currentIdentities(including calendars: [CalendarInfo]) -> [CalendarIdentity] {
        var identities = calendarList.map(\.identity)
        var seen = Set(identities.map(\.id))
        for calendar in calendars where seen.insert(calendar.id).inserted {
            identities.append(calendar.identity)
        }
        return identities
    }

    // MARK: - Events

    /// Events overlapping `interval` that have already been read, if any (nil while screen-locked).
    func cachedEvents(in interval: DateInterval) -> [CalendarEvent]? {
        guard !isScreenLocked else { return nil }
        return cache.events(in: interval)
    }

    /// Visible event occurrences overlapping `interval`, in display order, reading on the reader's
    /// queue if they haven't been read since the data last changed. Empty if canceled or
    /// screen-locked; a canceled or lock-overtaken read is never kept.
    func loadEvents(in interval: DateInterval) async -> [CalendarEvent] {
        guard !isScreenLocked else { return [] }
        let lockGen = lockGeneration
        readsInProgress += 1
        defer {
            readsInProgress -= 1
            if isScreenLocked, !isMenuOpen, readsInProgress == 0 {
                resetReader()
            }
        }
        await pendingReset?.value
        guard !Task.isCancelled, !isScreenLocked, lockGeneration == lockGen, access == .granted else { return [] }
        if let cached = cache.events(in: interval) { return cached }
        let revisionAtStart = revision
        guard let events = await reader.events(in: interval, hidden: hidden) else { return [] }
        guard !isScreenLocked, lockGeneration == lockGen else { return [] }
        let now = Date()
        if revision == revisionAtStart, Self.keepsRead(of: interval, now: now, isMenuOpen: isMenuOpen) {
            cache.remember(events, for: interval, now: now)
        }
        scheduleDeferredReconcileIfNeeded()
        return events
    }

    /// A read is kept while the menu is open, and once it has closed only if it's the grid the
    /// next opening shows, so a read that finishes after closing can't undo the trim.
    nonisolated static func keepsRead(of interval: DateInterval, now: Date, isMenuOpen: Bool) -> Bool {
        isMenuOpen || interval.contains(now)
    }

    /// All-day first, then by start, end and title; the calendar and the event break remaining
    /// ties, so equal events never swap places between reads.
    nonisolated static func displayOrder(_ a: CalendarEvent, _ b: CalendarEvent) -> Bool {
        if a.isAllDay != b.isAllDay { return a.isAllDay }
        if a.start != b.start { return a.start < b.start }
        if a.end != b.end { return a.end < b.end }
        let byTitle = a.title.localizedStandardCompare(b.title)
        if byTitle != .orderedSame { return byTitle == .orderedAscending }
        if a.calendarID != b.calendarID { return a.calendarID < b.calendarID }
        return a.calendarItemIdentifier < b.calendarItemIdentifier
    }
}
