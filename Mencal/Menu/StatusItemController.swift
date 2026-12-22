import AppKit
import CoreGraphics
import Dispatch
import Foundation
import Observation
import os
import SwiftUI

/// The menu bar item: displays the formatted date, day badge, or next event, and attaches a real
/// `NSMenu` via `statusItem.menu` so macOS handles glide-to-open between menu extras, `Ctrl+F8`
/// keyboard traversal, native status-bar pill highlight, and bright Liquid Glass spacing.
/// Corner-flip alignment (left-aligned when fitting rightward, right-aligned to the button's
/// trailing edge otherwise) is driven through public `NSMenuDelegate.confinementRect(for:on:)`.
final class StatusItemController: NSObject, NSMenuDelegate {
    private let ticker: DateTicker
    private let store: CalendarStore
    private let defaults: UserDefaults

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let hotKey: GlobalHotKey
    private var isOpeningFromHotKey = false
    private var isOpeningFallbackPopUp = false
    private weak var pendingKeyEquivalentItem: NSMenuItem?

    private let calendarItem = NSMenuItem()
    private let settingsItem = NSMenuItem()
    private let openItem = NSMenuItem()
    private let newEventItem = NSMenuItem()
    private let agendaSession = MenuAgendaSession()
    private let eventsEndSeparator = NSMenuItem.separator()
    /// Kept so syncs that change nothing visible preserve hover, open submenus, and disclosures.
    private var selection: DaySelection?
    private var textFitter: TextFitter?
    private var barImages: BarImages?
    private var openingApp: CalendarApp?
    private var keyBridge: CalendarKeyBridge?
    private var opening = MenuOpeningState()
    private var openingScreen: NSScreen?
    private var lastFittedAvailableHeight: CGFloat?
    private var heightMetrics: MenuHeightMetrics?
    /// Suppresses intermediate event-item rebuilds during the calendar view's initial layout pass.
    private var isPreparing = false
    private var stages = OpeningStages()
    private var signpostID = OSSignpostID.invalid

    private var keyMonitor: Any?
    private var hotKeyMonitor: Any?
    private var terminateObserver: (any NSObjectProtocol)?
    private var activeObserver: (any NSObjectProtocol)?

    private var tickerTask: Task<Void, Never>?
    private var defaultsTask: Task<Void, Never>?
    private var storeTask: Task<Void, Never>?
    private var nextEventLoadTask: Task<Void, Never>?
    private var calendarAppTask: Task<Void, Never>?
    private var cachedCalendarApp: CalendarApp?
    private var lastChosenCalendarAppID: String?
    private var nextEventLoad = NextEventLoadState()
    private var hasNextEvent = false
    private var renderedIconDay: Int?
    private var showingFallbackIcon = false

    private static let log = Logger(category: "StatusItemController")
    private static let signposter = OSSignposter(subsystem: "com.picardas.Mencal", category: "Opening")
    static let screenMargin: CGFloat = 36
    /// Carbon `kEventHotKeyPressed` subtype delivered on `.systemDefined` events.
    private static let systemDefinedHotKeySubtype: Int16 = 6

    init(
        ticker: DateTicker,
        store: CalendarStore,
        hotKey: GlobalHotKey = GlobalHotKey(),
        defaults: UserDefaults = .standard,
        defaultsCenter: NotificationCenter = .default,
        autosaveName: NSStatusItem.AutosaveName? = "MencalDate"
    ) {
        self.ticker = ticker
        self.store = store
        self.hotKey = hotKey
        self.defaults = defaults
        super.init()

        buildMenu()
        Self.configureStatusItem(statusItem, menu: menu, autosaveName: autosaveName)

        updateLabel()
        syncHotKey()
        refreshCalendarApp()

        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.hotKey.unregister() }
            } else {
                Task { @MainActor [weak self] in self?.hotKey.unregister() }
            }
        }
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.refreshCalendarApp() }
            } else {
                Task { @MainActor [weak self] in self?.refreshCalendarApp() }
            }
        }

        // The title depends on the date, store events/access, and settings.
        tickerTask = Task { [weak self, ticker] in
            for await _ in Observations({ ticker.now }) {
                self?.updateLabel()
            }
        }
        defaultsTask = Task { [weak self] in
            for await _ in defaultsCenter.messages(of: UserDefaults.self, for: .didChange) {
                guard let self else { continue }
                self.updateLabel()
                self.syncHotKey()
                let chosen = self.defaults.string(forKey: PrefKey.calendarApp) ?? PrefDefault.calendarApp
                if chosen != self.lastChosenCalendarAppID {
                    self.refreshCalendarApp()
                }
            }
        }
        storeTask = Task { [weak self, store] in
            for await _ in Observations({ (store.access, store.revision, store.isScreenLocked, store.isAsleep) }) {
                guard let self else { continue }
                if store.isScreenLocked {
                    self.menu.cancelTracking()
                }
                self.nextEventLoad.reset()
                self.updateLabel()
            }
        }
    }

    isolated deinit {
        tickerTask?.cancel()
        defaultsTask?.cancel()
        storeTask?.cancel()
        nextEventLoadTask?.cancel()
        calendarAppTask?.cancel()
        removeMenuMonitors()
        if let terminateObserver {
            NotificationCenter.default.removeObserver(terminateObserver)
        }
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
        hotKey.unregister()
        menu.cancelTracking()
        calendarItem.view = nil
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    // MARK: - Menu

    private func buildMenu() {
        menu.delegate = self
        menu.autoenablesItems = false
        Self.addFixedItems(
            to: menu,
            calendarItem: calendarItem,
            settingsItem: settingsItem,
            openItem: openItem,
            newEventItem: newEventItem,
            target: self
        )
    }

    static func addFixedItems(
        to menu: NSMenu,
        calendarItem: NSMenuItem,
        settingsItem: NSMenuItem,
        openItem: NSMenuItem,
        newEventItem: NSMenuItem = NSMenuItem(),
        target: AnyObject
    ) {
        menu.addItem(calendarItem)
        menu.addItem(.separator())

        // No target: the responder chain delivers it to the app delegate.
        settingsItem.title = String(localized: "Settings…")
        settingsItem.action = #selector(AppDelegate.showSettings(_:))
        settingsItem.target = nil
        settingsItem.keyEquivalent = ","
        settingsItem.keyEquivalentModifierMask = [.command]
        menu.addItem(settingsItem)

        // Named after the calendar app as each opening is prepared.
        openItem.title = String(localized: "Open Calendar")
        openItem.action = #selector(StatusItemController.openCalendar)
        openItem.target = target
        openItem.keyEquivalent = ""
        openItem.keyEquivalentModifierMask = []
        menu.addItem(openItem)

        newEventItem.title = String(localized: "New Event…")
        newEventItem.action = #selector(StatusItemController.newEventOnSelectedDay)
        newEventItem.target = target
        newEventItem.keyEquivalent = ""
        newEventItem.keyEquivalentModifierMask = [.option]
        newEventItem.isAlternate = true
        menu.addItem(newEventItem)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(
            title: String(localized: "Quit"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        ))
    }

    // MARK: - NSMenuDelegate

    func confinementRect(for menu: NSMenu, on screen: NSScreen?) -> NSRect {
        guard menu === self.menu,
              !isOpeningFallbackPopUp,
              let button = statusItem.button,
              let buttonWindow = button.window,
              let targetScreen = screen ?? buttonWindow.screen
        else { return .zero }

        openingScreen = targetScreen
        if calendarItem.view != nil, currentAvailableHeight != lastFittedAvailableHeight {
            fitEventItems()
        }

        let anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        guard targetScreen.frame.intersects(anchor) else { return .zero }
        let estimatedWidth = max(menu.size.width, calendarItem.view?.frame.width ?? 0, defaultMenuWidth)
        let isRTL = button.userInterfaceLayoutDirection == .rightToLeft
        return Self.confinementRect(
            forAnchor: anchor,
            menuWidth: estimatedWidth,
            screenFrame: targetScreen.frame,
            isRightToLeft: isRTL,
            isOpeningFallbackPopUp: isOpeningFallbackPopUp
        )
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        apply(opening.needsUpdate())
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        pendingKeyEquivalentItem = nil
        // Nothing prepared yet (no `menuNeedsUpdate` call): this opening's timings start here.
        if !opening.isPrepared { beginStages() }
        let began = ContinuousClock.now
        stages.mark(.willOpenBegan, at: began)
        let interval = Self.signposter.beginInterval("menuWillOpen", id: signpostID)

        // Before anything else, so the 16pt corner and gray highlight apply before the first frame.
        time(.glassCorner) { MenuGlassCorner.apply(defaults: defaults) }
        time(.grayHighlight) { MenuGrayHighlight.apply(to: menu, defaults: defaults) }
        let effects = opening.willOpen()
        time(.store) { store.menuWillOpen() }
        apply(effects)
        if calendarItem.view != nil, currentAvailableHeight != lastFittedAvailableHeight {
            fitEventItems()
        }
        applyStatusBarCornerAlignment(to: menu)
        syncMinuteTicks()
        installMenuMonitors()

        Self.signposter.endInterval("menuWillOpen", interval)
        stages.mark(.willOpenEnded, at: .now)
        Self.log.debug("\(self.stages.line, privacy: .public)")
    }

    func menuHasKeyEquivalent(
        _ menu: NSMenu,
        for event: NSEvent,
        target: AutoreleasingUnsafeMutablePointer<AnyObject?>,
        action: UnsafeMutablePointer<Selector?>
    ) -> Bool {
        false
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        guard menu === self.menu else { return }
        let keyCode = NSApplication.shared.currentEvent?.type == .keyDown
            ? NSApplication.shared.currentEvent?.keyCode
            : nil
        agendaSession.updateHighlight(to: item, triggerKeyCode: keyCode)
    }

    func menuDidClose(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        removeMenuMonitors()
        agendaSession.clearHighlight()
        let closingGeneration = opening.generation
        apply(opening.didClose())
        syncMinuteTicks()
        // Release the view and this opening's items while closed, but not mid-action: closing
        // can be triggered by clicking an event row or Join button inside the menu.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.apply(self.opening.afterClosing(generation: closingGeneration))
        }
    }

    private func beginStages() {
        stages = OpeningStages()
        signpostID = Self.signposter.makeSignpostID()
    }

    private func time<T>(_ stage: OpeningStages.Stage, _ body: () -> T) -> T {
        let name = stage.signpostName
        let interval = Self.signposter.beginInterval(name, id: signpostID)
        let start = ContinuousClock.now
        defer {
            stages.record(stage, start.duration(to: .now))
            Self.signposter.endInterval(name, interval)
        }
        return body()
    }

    /// Builds the calendar view fresh for each opening so its state starts from today and its
    /// size stays fixed for the lifetime of the opening.
    private func prepareCalendar() {
        if !opening.isTracking { beginStages() }
        stages.mark(.prepareBegan, at: .now)
        let interval = Self.signposter.beginInterval("prepareCalendar", id: signpostID)
        defer {
            Self.signposter.endInterval("prepareCalendar", interval)
            stages.mark(.prepareEnded, at: .now)
        }

        time(.access) {
            store.applyPendingChange()
            store.refreshAccess()
        }
        time(.ticker) { ticker.refresh() }
        time(.calendarApp) {
            let app = cachedCalendarApp ?? .appleCalendar
            openingApp = app
            updateCalendarActionMenuItems()
            refreshCalendarApp(updateOpenMenu: true)
        }
        let view = time(.hostingView) {
            let dismiss = DismissMenuAction { [weak self] in self?.menu.cancelTracking() }
            let showDay = ShowDayEventsAction { [weak self] in self?.showEvents(for: $0) }
            let openDay = OpenDayAction { [weak self] day in
                guard let self else { return }
                (self.openingApp ?? self.cachedCalendarApp ?? .current(defaults: self.defaults)).show(day: day)
            }
            let newEventOnDay = NewEventOnDayAction { [weak self] day in
                guard let self else { return }
                let timeZone = self.selection?.calendar.timeZone ?? .autoupdatingCurrent
                (self.openingApp ?? self.cachedCalendarApp ?? .current(defaults: self.defaults)).newEvent(on: day, timeZone: timeZone)
            }
            let gestures = CalendarGestures()
            let keyBridge = CalendarKeyBridge()
            self.keyBridge = keyBridge

            let rootView = CalendarMenuView(now: ticker.now, calendar: .autoupdatingCurrent)
                .environment(ticker)
                .environment(store)
                .environment(gestures)
                .environment(keyBridge)
                .environment(\.dismissMenu, dismiss)
                .environment(\.showDayEvents, showDay)
                .environment(\.openDay, openDay)
                .environment(\.newEventOnDay, newEventOnDay)
            let view = CalendarHostingView(rootView: rootView)
            view.gestures = gestures
            return view
        }
        time(.layout) {
            isPreparing = true
            view.layoutSubtreeIfNeeded()
            isPreparing = false
        }
        time(.fittingSize) {
            let size = view.fittingSize
            view.sizingOptions = []
            view.setFrameSize(size)
            view.autoresizingMask = [.width]
        }
        time(.menuItem) { calendarItem.view = view }
        time(.eventItems) {
            textFitter = nil
            barImages = nil
            heightMetrics = nil
            fitEventItems()
        }

        // If `menuNeedsUpdate` ran without an opening (an accessibility probe, say), drop the view
        // on the next default-mode turn unless this generation already opened or was replaced.
        let generation = opening.generation
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.apply(self.opening.afterPreparing(generation: generation))
            }
        }
    }

    private func clearPreparedOpening() {
        calendarItem.view = nil
        keyBridge = nil
        openingScreen = nil
        lastFittedAvailableHeight = nil
        heightMetrics = nil
    }

    private func apply(_ effects: [MenuOpeningState.Effect]) {
        for effect in effects {
            switch effect {
            case .prepare:
                prepareCalendar()
            case .discardView:
                clearPreparedOpening()
                selection = nil
                textFitter = nil
                barImages = nil
                openingApp = nil
                agendaSession.clear(in: menu, separator: eventsEndSeparator)
            case .releaseOpening:
                clearPreparedOpening()
                selection = nil
                textFitter = nil
                barImages = nil
                openingApp = nil
                agendaSession.clear(in: menu, separator: eventsEndSeparator)
                store.menuDidClose()
            }
        }
    }

    private func updateCalendarActionMenuItems() {
        let app = openingApp ?? cachedCalendarApp ?? .appleCalendar
        let fitter = TextFitter(menuWidth: selection?.width ?? defaultMenuWidth)
        openItem.title = fitter.topLevelTitle(app.openTitle)
        let title = selection.map { app.newEventTitle(for: $0.day, today: $0.today, calendar: $0.calendar) } ?? app.newEventTitle
        newEventItem.title = fitter.topLevelTitle(title)
    }

    @objc private func openCalendar() {
        (openingApp ?? cachedCalendarApp ?? .current(defaults: defaults)).open()
    }

    @objc private func newEventOnSelectedDay() {
        let timeZone = selection?.calendar.timeZone ?? .autoupdatingCurrent
        let day = selection?.day ?? Calendar.autoupdatingCurrent.startOfDay(for: ticker.now)
        (openingApp ?? cachedCalendarApp ?? .current(defaults: defaults)).newEvent(on: day, timeZone: timeZone)
    }

    private func refreshCalendarApp(updateOpenMenu: Bool = false) {
        let chosen = defaults.string(forKey: PrefKey.calendarApp) ?? PrefDefault.calendarApp
        lastChosenCalendarAppID = chosen
        calendarAppTask?.cancel()
        calendarAppTask = Task { [weak self] in
            let app = await Task.detached(priority: .utility) {
                CalendarApp.current(chosenBundleID: chosen)
            }.value
            guard !Task.isCancelled, let self else { return }
            self.cachedCalendarApp = app
            if updateOpenMenu, self.opening.isPrepared || self.opening.isTracking {
                self.openingApp = app
                self.updateCalendarActionMenuItems()
            }
        }
    }

    // MARK: - Event items

    private func showEvents(for selection: DaySelection) {
        if let current = self.selection, current.showsSameItems(as: selection) { return }
        self.selection = selection
        updateCalendarActionMenuItems()
        guard !isPreparing else { return }
        fitEventItems()
    }

    private func resolvedHeightMetrics() -> MenuHeightMetrics {
        if let heightMetrics { return heightMetrics }
        let measured = MenuHeightMetrics.measure()
        heightMetrics = measured
        return measured
    }

    private func fitEventItems() {
        guard let selection, let parts = eventParts(for: selection) else {
            return replaceEventItems(with: [])
        }
        let availableHeight = currentAvailableHeight
        lastFittedAvailableHeight = availableHeight
        Self.fitEventItems(
            parts: parts,
            in: menu,
            before: settingsItem,
            separator: eventsEndSeparator,
            session: agendaSession,
            availableHeight: availableHeight,
            metrics: resolvedHeightMetrics()
        )
    }

    /// Inserts the selected day's agenda items before `anchor` (followed by `separator`) and
    /// trims upcoming lookahead rows, then the collapsed upcoming disclosure, then selected-day rows
    /// to fit `availableHeight`. A remembered expanded earlier section then gets the room that's
    /// left (with one row's budget reserved beforehand so its overflow item doesn't push the
    /// footer off screen).
    static func fitEventItems(
        parts: DayEventMenuItems.Parts,
        in menu: NSMenu,
        before anchor: NSMenuItem,
        separator: NSMenuItem,
        session: MenuAgendaSession,
        availableHeight: CGFloat?,
        metrics: MenuHeightMetrics = .measure()
    ) {
        let maxHeight = availableHeight.map { $0 - screenMargin }
        let reserveForEarlier: CGFloat = (parts.isEarlierExpanded && parts.earlierRows != nil)
            ? metrics.standardItemHeight
            : 0
        fitSections(
            parts: parts,
            in: menu,
            before: anchor,
            separator: separator,
            session: session,
            maxHeight: maxHeight.map { $0 - reserveForEarlier },
            hardMaxHeight: maxHeight,
            metrics: metrics
        )
        guard parts.isEarlierExpanded,
              let disclosure = parts.earlierDisclosure.first,
              let earlierRows = parts.earlierRows,
              menu.index(of: disclosure) >= 0
        else { return }
        if !session.toggleDisclosure(
            after: disclosure,
            in: menu,
            isExpanded: true,
            maxHeight: maxHeight,
            metrics: metrics,
            rows: earlierRows
        ) {
            session.clearEarlierExpanded()
            (disclosure.view as? MenuDisclosureItemView)?.setExpanded(false)
        }
    }

    private static func fitSections(
        parts: DayEventMenuItems.Parts,
        in menu: NSMenu,
        before anchor: NSMenuItem,
        separator: NSMenuItem,
        session: MenuAgendaSession,
        maxHeight: CGFloat?,
        hardMaxHeight: CGFloat?,
        metrics: MenuHeightMetrics
    ) {
        let start = parts.rowsAreEvents ? parts.rows.count : 0
        var includeUpcoming = true
        var upcomingIsScrollable = false

        func registerLiveUpcomingExpanded(isTruncated: Bool) {
            guard parts.isUpcomingExpanded,
                  let upcomingDisclosure = parts.upcomingDisclosure
            else { return }
            let disclosureIndex = menu.index(of: upcomingDisclosure)
            let sepIndex = menu.index(of: separator)
            guard disclosureIndex >= 0, sepIndex > disclosureIndex + 1 else { return }
            let liveItems = Array(menu.items[(disclosureIndex + 1)..<sepIndex])
            session.registerExpanded(liveItems, for: upcomingDisclosure, isTruncated: isTruncated)
        }

        guard let targetMax = maxHeight else {
            session.replace(
                with: parts.items(limit: DayEventMenuItems.maxShownEvents),
                in: menu,
                before: anchor,
                separator: separator
            )
            registerLiveUpcomingExpanded(isTruncated: false)
            return
        }

        let currentAgendaHeight = metrics.height(of: session.eventItems.filter { $0.menu === menu })
            + (separator.menu === menu ? metrics.separatorHeight : 0)
        let fixedHeight = menu.size.height - currentAgendaHeight

        func predictedFits(limit: Int, includeUpcomingSection: Bool) -> Bool {
            let itemsHeight = parts.predictedHeight(
                limit: limit,
                includeUpcomingSection: includeUpcomingSection,
                metrics: metrics
            )
            let hasAny = itemsHeight > 0
            return fixedHeight + itemsHeight + (hasAny ? metrics.separatorHeight : 0) <= targetMax
        }

        var todayLimit = DayEventMenuItems.maxShownEvents
        var chosenOverride: [NSMenuItem]?

        if !predictedFits(limit: todayLimit, includeUpcomingSection: true) {
            if parts.isUpcomingExpanded,
               let upcomingSeparator = parts.upcomingSeparator,
               let upcomingDisclosure = parts.upcomingDisclosure,
               let upcomingRows = parts.upcomingRows {
                todayLimit = start
                let baseWithoutUpcoming = fixedHeight
                    + parts.predictedHeight(limit: start, includeUpcomingSection: false, metrics: metrics)
                    + metrics.separatorHeight
                let upcomingChromeHeight = metrics.separatorHeight + metrics.height(of: upcomingDisclosure)
                let availableUpcomingBodyHeight = floor(targetMax - baseWithoutUpcoming - upcomingChromeHeight)
                if let scrollItems = upcomingRows.scrollableItems?(availableUpcomingBodyHeight, metrics),
                   !scrollItems.isEmpty {
                    chosenOverride = parts.items(limit: start, includeUpcomingSection: false)
                        + [upcomingSeparator, upcomingDisclosure]
                        + scrollItems
                    includeUpcoming = true
                    upcomingIsScrollable = true
                } else {
                    includeUpcoming = false
                }
            } else {
                todayLimit = start
                includeUpcoming = false
            }

            if !upcomingIsScrollable,
               start > 0,
               !predictedFits(limit: todayLimit, includeUpcomingSection: includeUpcoming) {
                includeUpcoming = false
                todayLimit = DayAgendaLogic.largestFittingCount(upTo: start) { candidate in
                    predictedFits(limit: candidate, includeUpcomingSection: false)
                }
            }
        }

        let chosen = chosenOverride ?? parts.items(limit: todayLimit, includeUpcomingSection: includeUpcoming)
        session.replace(with: chosen, in: menu, before: anchor, separator: separator)

        let limitHeight = hardMaxHeight ?? targetMax
        if menu.size.height > limitHeight {
            Self.log.notice(
                "Agenda height \(menu.size.height, privacy: .public) exceeded budget \(limitHeight, privacy: .public) for \(chosen.count, privacy: .public) items; trimming to fit"
            )
            if parts.isUpcomingExpanded,
               includeUpcoming,
               let upcomingDisclosure = parts.upcomingDisclosure,
               let upcomingRows = parts.upcomingRows,
               upcomingDisclosure.menu === menu {
                let disclosureIndex = menu.index(of: upcomingDisclosure)
                let sepIndex = menu.index(of: separator)
                let liveBodyItems = (disclosureIndex >= 0 && sepIndex > disclosureIndex + 1)
                    ? Array(menu.items[(disclosureIndex + 1)..<sepIndex])
                    : []
                if let scrollView = liveBodyItems.first?.view as? UpcomingScrollMenuItemView {
                    let excess = ceil(menu.size.height - limitHeight)
                    let adjusted = scrollView.viewportHeight - excess
                    if adjusted >= scrollView.minViewportHeight {
                        scrollView.setViewportHeight(adjusted)
                    }
                } else {
                    let currentBodyHeight = metrics.height(of: liveBodyItems)
                    let availableBody = floor(currentBodyHeight - ceil(menu.size.height - limitHeight))
                    if let scrollItems = upcomingRows.scrollableItems?(availableBody, metrics), !scrollItems.isEmpty {
                        if let firstBody = liveBodyItems.first {
                            session.removeTrackedItems(startingAt: firstBody, before: separator, in: menu)
                        }
                        for item in scrollItems {
                            session.insertItemInPlace(item, in: menu, before: separator)
                        }
                        upcomingIsScrollable = true
                        if menu.size.height > limitHeight,
                           let scrollView = scrollItems.first?.view as? UpcomingScrollMenuItemView {
                            let excess = ceil(menu.size.height - limitHeight)
                            let adjusted = scrollView.viewportHeight - excess
                            if adjusted >= scrollView.minViewportHeight {
                                scrollView.setViewportHeight(adjusted)
                            }
                        }
                    }
                }
                if menu.size.height > limitHeight {
                    includeUpcoming = false
                    upcomingIsScrollable = false
                    if let upcomingSeparator = parts.upcomingSeparator, upcomingSeparator.menu === menu {
                        session.removeTrackedItems(startingAt: upcomingSeparator, before: separator, in: menu)
                    }
                }
            } else if includeUpcoming, menu.size.height > limitHeight {
                includeUpcoming = false
                upcomingIsScrollable = false
                if let upcomingSeparator = parts.upcomingSeparator, upcomingSeparator.menu === menu {
                    session.removeTrackedItems(startingAt: upcomingSeparator, before: separator, in: menu)
                }
            }
            if todayLimit > 0, start > 0, menu.size.height > limitHeight {
                let fallbackStart = min(start, todayLimit) - 1
                var trailingPlaceholder: NSMenuItem?
                if parts.beyondCap == 0 && todayLimit >= start {
                    let placeholder = NSMenuItem(title: DayAgendaLogic.moreLabel(count: 1), action: nil, keyEquivalent: "")
                    session.insertItemInPlace(placeholder, in: menu, before: separator)
                    trailingPlaceholder = placeholder
                } else {
                    let sepIndex = menu.index(of: separator)
                    if sepIndex > 0 {
                        trailingPlaceholder = menu.items[sepIndex - 1]
                    }
                }
                for candidate in stride(from: fallbackStart, through: 0, by: -1) {
                    todayLimit = candidate
                    session.removeItemInPlace(parts.rows[candidate], from: menu)
                    if let trailingPlaceholder {
                        trailingPlaceholder.title = DayAgendaLogic.moreLabel(count: (start - candidate) + parts.beyondCap)
                    }
                    if menu.size.height <= limitHeight { break }
                }
                if let trailingPlaceholder {
                    session.removeItemInPlace(trailingPlaceholder, from: menu)
                    for item in parts.trailing(todayLimit) {
                        session.insertItemInPlace(item, in: menu, before: separator)
                    }
                }
            }
            if menu.size.height > limitHeight {
                session.trimTrailingItems(in: menu, separator: separator, whileExceeding: limitHeight)
            }
        }

        if parts.isUpcomingExpanded, includeUpcoming {
            registerLiveUpcomingExpanded(isTruncated: upcomingIsScrollable)
        }
    }

    private func eventParts(for selection: DaySelection) -> DayEventMenuItems.Parts? {
        let fitter = textFitter ?? TextFitter(menuWidth: selection.width)
        textFitter = fitter
        let bars = barImages ?? BarImages()
        barImages = bars
        let app = openingApp ?? cachedCalendarApp ?? .appleCalendar
        let upcomingExpanded = MenuAgendaSession.isUpcomingExpanded(defaults: defaults)
        let day = selection.day
        return DayEventMenuItems.parts(
            for: selection,
            isUpcomingExpanded: upcomingExpanded,
            isEarlierExpanded: agendaSession.isEarlierExpanded(for: day),
            fitter: fitter,
            bars: bars,
            calendarApp: app,
            target: self,
            openEvent: #selector(openEvent(_:)),
            openCalendar: #selector(openCalendar),
            onOpenEvent: { [weak self, defaults] event in
                (self?.openingApp ?? self?.cachedCalendarApp ?? .current(defaults: defaults)).show(event)
            },
            onJoinMeeting: { url in
                MeetingLinkOpener.open(url)
            },
            onToggleEarlier: { [weak self] disclosureItem, isExpanded, rows in
                guard let self else { return }
                let didToggle = self.agendaSession.toggleDisclosure(
                    after: disclosureItem,
                    in: self.menu,
                    isExpanded: isExpanded,
                    maxHeight: self.maxMenuHeight,
                    metrics: self.resolvedHeightMetrics(),
                    rows: rows
                )
                if didToggle {
                    self.agendaSession.setEarlierExpanded(isExpanded, for: day)
                } else {
                    self.agendaSession.setEarlierExpanded(false, for: day)
                    (disclosureItem.view as? MenuDisclosureItemView)?.setExpanded(false)
                }
            },
            onToggleUpcoming: { [weak self, defaults] disclosureItem, isExpanded, rows in
                guard let self else { return }
                let didToggle = self.agendaSession.toggleDisclosure(
                    after: disclosureItem,
                    in: self.menu,
                    isExpanded: isExpanded,
                    maxHeight: self.maxMenuHeight,
                    metrics: self.resolvedHeightMetrics(),
                    rows: rows
                )
                if didToggle {
                    MenuAgendaSession.setUpcomingExpanded(isExpanded, defaults: defaults)
                } else {
                    (disclosureItem.view as? MenuDisclosureItemView)?.setExpanded(false)
                }
            }
        )
    }

    private var currentAvailableHeight: CGFloat? {
        guard calendarItem.view != nil, let targetScreen = screen else { return nil }
        let anchorWindowMinY: CGFloat?
        if !isOpeningFallbackPopUp,
           let buttonWindow = statusItem.button?.window,
           buttonWindow.frame.height > 0,
           buttonWindow.screen === targetScreen,
           targetScreen.frame.intersects(buttonWindow.frame) {
            anchorWindowMinY = buttonWindow.frame.minY
        } else {
            anchorWindowMinY = nil
        }
        return MenuPopUpGeometry.availableMenuHeight(
            screenFrame: targetScreen.frame,
            visibleFrame: targetScreen.visibleFrame,
            anchorWindowMinY: anchorWindowMinY,
            statusBarThickness: NSStatusBar.system.thickness,
            isOpeningFallbackPopUp: isOpeningFallbackPopUp
        )
    }

    private var maxMenuHeight: CGFloat? {
        currentAvailableHeight.map { $0 - Self.screenMargin }
    }

    private func replaceEventItems(with items: [NSMenuItem]) {
        if items.isEmpty {
            lastFittedAvailableHeight = nil
        }
        agendaSession.replace(with: items, in: menu, before: settingsItem, separator: eventsEndSeparator)
    }

    @objc private func openEvent(_ sender: NSMenuItem) {
        guard let event = sender.representedObject as? CalendarEvent else { return }
        (openingApp ?? cachedCalendarApp ?? .current(defaults: defaults)).show(event)
    }

    // MARK: - Scoped keyboard & global hotkey tracking monitors

    private func installMenuMonitors() {
        removeMenuMonitors()

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleTrackingKeyDown(event) ?? event
        }

        if hotKey.isRegistered {
            hotKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .systemDefined) { [weak self] event in
                guard let self,
                      event.subtype.rawValue == Self.systemDefinedHotKeySubtype,
                      self.opening.isTracking else {
                    return event
                }
                self.menu.cancelTracking()
                return nil
            }
        }
    }

    private func removeMenuMonitors() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let hotKeyMonitor {
            NSEvent.removeMonitor(hotKeyMonitor)
            self.hotKeyMonitor = nil
        }
    }

    /// Returns the first visible, enabled item in `menu` whose key equivalent matches `event`.
    static func matchingKeyEquivalentItem(in menu: NSMenu, for event: NSEvent) -> NSMenuItem? {
        let mask: NSEvent.ModifierFlags = [.command, .control, .option, .shift]
        let modifiers = event.modifierFlags.intersection(mask)
        guard let characters = event.charactersIgnoringModifiers?.lowercased(), !characters.isEmpty else {
            return nil
        }
        return menu.items.first { item in
            guard !item.isHidden,
                  item.isEnabled,
                  !item.isSeparatorItem,
                  item.action != nil,
                  !item.keyEquivalent.isEmpty,
                  item.keyEquivalent.lowercased() == characters
            else { return false }
            var expected = item.keyEquivalentModifierMask.intersection(mask)
            if item.keyEquivalent != item.keyEquivalent.lowercased() {
                expected.insert(.shift)
            }
            return expected == modifiers
        }
    }

    static func highlightedItemKind(for item: NSMenuItem?) -> MenuKeyRouting.HighlightedItemKind {
        switch item {
        case nil: .none
        case let item? where item.view is MenuDisclosureItemView: .disclosure
        case let item? where item.view is UpcomingScrollMenuItemView: .scrollContainer
        case let item? where item.view is any MenuEventRowView: .eventRow
        case let item?: .nativeItem(hasSubmenu: item.hasSubmenu)
        }
    }

    static func dispatchTrackingDecision(
        _ decision: MenuKeyRouting.Decision,
        event: NSEvent,
        highlightedItem: NSMenuItem?,
        sendToCalendar: (CalendarKey) -> Void
    ) -> NSEvent? {
        switch decision {
        case .toggleDisclosure:
            guard let disclosure = highlightedItem?.view as? MenuDisclosureItemView else { return event }
            disclosure.toggle()
            return nil
        case .stepScroll(let delta):
            guard let scroller = highlightedItem?.view as? UpcomingScrollMenuItemView,
                  scroller.stepSelection(by: delta)
            else { return event }
            return nil
        case .openEvent:
            if let scroller = highlightedItem?.view as? UpcomingScrollMenuItemView {
                return scroller.activateSelectedEvent() ? nil : event
            }
            guard let row = highlightedItem?.view as? any MenuEventRowView else { return event }
            row.openEvent()
            return nil
        case .sendToCalendar(let key):
            sendToCalendar(key)
            return nil
        case .passToMenu:
            return event
        }
    }

    static func handleTrackingKeyDown(
        _ event: NSEvent,
        in menu: NSMenu,
        calendarItem: NSMenuItem,
        highlightedItem rawHighlightedItem: NSMenuItem? = nil,
        keyBridge: CalendarKeyBridge?,
        defaults: UserDefaults,
        isRightToLeft: Bool,
        onPendingKeyEquivalent: (NSMenuItem) -> Void
    ) -> NSEvent? {
        if let item = matchingKeyEquivalentItem(in: menu, for: event) {
            if !event.isARepeat {
                onPendingKeyEquivalent(item)
            }
            return nil
        }

        let highlightedItem = rawHighlightedItem === calendarItem ? nil : rawHighlightedItem
        let highlightedKind = highlightedItemKind(for: highlightedItem)
        let flags = event.modifierFlags
        let characters = flags.contains(.option)
            ? (event.characters ?? "")
            : (event.charactersIgnoringModifiers ?? "")
        let decision = MenuKeyRouting.decide(
            keyCode: event.keyCode,
            characters: characters,
            hasCommand: flags.contains(.command),
            hasControl: flags.contains(.control),
            hasOption: flags.contains(.option),
            hasShift: flags.contains(.shift),
            highlighted: highlightedKind,
            calendarKeyboardEnabled: CalendarKeyboard.isEnabled(in: defaults),
            zoom: keyBridge?.currentZoom ?? .month,
            isRightToLeft: isRightToLeft
        )
        if case .sendToCalendar = decision, keyBridge == nil {
            return event
        }
        return dispatchTrackingDecision(
            decision,
            event: event,
            highlightedItem: highlightedItem,
            sendToCalendar: { key in
                keyBridge?.send(key)
            }
        )
    }

    func handleTrackingKeyDown(_ event: NSEvent) -> NSEvent? {
        Self.handleTrackingKeyDown(
            event,
            in: menu,
            calendarItem: calendarItem,
            highlightedItem: menu.highlightedItem,
            keyBridge: keyBridge,
            defaults: defaults,
            isRightToLeft: statusItem.button?.userInterfaceLayoutDirection == .rightToLeft
        ) { item in
            pendingKeyEquivalentItem = item
            menu.cancelTracking()
            RunLoop.main.perform(inModes: [.default]) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, let item = self.pendingKeyEquivalentItem else { return }
                    self.pendingKeyEquivalentItem = nil
                    let index = self.menu.index(of: item)
                    guard index >= 0 else { return }
                    self.menu.performActionForItem(at: index)
                }
            }
        }
    }

    // MARK: - Global hotkey

    private func syncHotKey() {
        let preference = HotKeyPreference.load(from: defaults)
        _ = hotKey.apply(preference) { [weak self] in
            self?.handleHotKeyPressed()
        }
    }

    private func handleHotKeyPressed() {
        guard !store.isScreenLocked else { return }
        if opening.isTracking {
            menu.cancelTracking()
            return
        }
        guard !isOpeningFromHotKey else { return }
        isOpeningFromHotKey = true
        // Open on `.default` run-loop mode so we never block Carbon's event handler or GCD main queue
        // while `NSMenu` runs its modal tracking loop.
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            MainActor.assumeIsolated {
                self?.openMenuFromHotKey()
            }
        }
    }

    /// Attaches `menu` directly to `statusItem` so AppKit handles menu-bar gliding, `Ctrl+F8`,
    /// and status-bar pill highlight; corner-flip alignment uses `confinementRect(for:on:)`.
    static func configureStatusItem(
        _ statusItem: NSStatusItem,
        menu: NSMenu,
        autosaveName: NSStatusItem.AutosaveName? = "MencalDate"
    ) {
        if let autosaveName {
            statusItem.autosaveName = autosaveName
        }
        statusItem.menu = menu
        if let button = statusItem.button {
            button.target = nil
            button.action = nil
            button.setAccessibilityHelp(String(localized: "Opens the calendar"))
        }
    }

    /// Whether `button` is visible on screen and clear of the display's notch/auxiliary area.
    static func isStatusButtonVisible(_ button: NSStatusBarButton?) -> Bool {
        guard let button,
              let buttonWindow = button.window,
              let buttonScreen = buttonWindow.screen
        else { return false }
        let anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        return isStatusButtonVisible(
            isWindowVisible: buttonWindow.isVisible,
            isOccluded: !buttonWindow.occlusionState.contains(.visible),
            isHidden: button.isHidden,
            windowHeight: buttonWindow.frame.height,
            buttonWidth: button.frame.width,
            anchorRect: anchor,
            screenFrame: buttonScreen.frame,
            auxiliaryTopRightArea: buttonScreen.auxiliaryTopRightArea
        )
    }

    /// Pure visibility check rejecting hidden, occluded, zero-sized, off-screen, or notch-covered buttons.
    nonisolated static func isStatusButtonVisible(
        isWindowVisible: Bool,
        isOccluded: Bool,
        isHidden: Bool = false,
        windowHeight: CGFloat,
        buttonWidth: CGFloat,
        anchorRect: CGRect,
        screenFrame: CGRect,
        auxiliaryTopRightArea: CGRect?
    ) -> Bool {
        guard isWindowVisible,
              !isOccluded,
              !isHidden,
              windowHeight > 0,
              buttonWidth > 0,
              screenFrame.intersects(anchorRect)
        else { return false }
        if let rightArea = auxiliaryTopRightArea,
           !rightArea.isEmpty,
           anchorRect.minX < rightArea.minX - 1 {
            return false
        }
        return true
    }

    private func openMenuFromHotKey() {
        isOpeningFromHotKey = false
        guard !store.isScreenLocked, !opening.isTracking else { return }
        if let button = statusItem.button, Self.isStatusButtonVisible(button) {
            button.performClick(nil)
        } else {
            isOpeningFallbackPopUp = true
            defer { isOpeningFallbackPopUp = false }
            apply(opening.needsUpdate())
            let mouseScreen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            let visible = mouseScreen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
            let width = max(menu.size.width, calendarItem.view?.frame.width ?? defaultMenuWidth)
            let origin = Self.fallbackPopUpOrigin(in: visible, calendarViewWidth: width)
            menu.popUp(
                positioning: nil,
                at: origin,
                in: nil
            )
        }
    }

    // MARK: - Geometry

    private var defaultMenuWidth: CGFloat {
        MonthGrid.width(showWeekNumbers: defaults.bool(forKey: PrefKey.showWeekNumbers))
            + CalendarMenuView.horizontalPadding * 2
    }

    private func applyStatusBarCornerAlignment(to menu: NSMenu) {
        guard !isOpeningFallbackPopUp else {
            MenuCornerAlignment.apply(to: menu, positioningRect: nil, defaults: defaults)
            return
        }
        guard let button = statusItem.button,
              let buttonWindow = button.window,
              buttonWindow.frame.height > 0,
              let targetScreen = openingScreen ?? buttonWindow.screen
        else { return }

        let anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        guard targetScreen.frame.intersects(anchor) else {
            MenuCornerAlignment.apply(to: menu, positioningRect: nil, defaults: defaults)
            return
        }
        let estimatedWidth = max(menu.size.width, calendarItem.view?.frame.width ?? 0, defaultMenuWidth)
        let positioningRect = MenuPopUpGeometry.statusBarPositioningRect(
            forAnchor: anchor,
            anchorHeight: buttonWindow.frame.height,
            menuWidth: estimatedWidth,
            screenFrame: targetScreen.frame,
            isRightToLeft: button.userInterfaceLayoutDirection == .rightToLeft
        )
        MenuCornerAlignment.apply(to: menu, positioningRect: positioningRect, defaults: defaults)
    }

    private var screen: NSScreen? {
        if isOpeningFallbackPopUp {
            return NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        }
        return openingScreen
            ?? statusItem.button?.window?.screen
            ?? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? NSScreen.main
    }

    nonisolated static func confinementRect(
        forAnchor anchorRect: CGRect,
        menuWidth: CGFloat,
        screenFrame: CGRect,
        isRightToLeft: Bool = false,
        isOpeningFallbackPopUp: Bool = false
    ) -> CGRect {
        guard !isOpeningFallbackPopUp else { return .zero }
        return MenuPopUpGeometry.confinementRect(
            forAnchor: anchorRect,
            menuWidth: menuWidth,
            screenFrame: screenFrame,
            isRightToLeft: isRightToLeft
        )
    }

    nonisolated static func fallbackPopUpOrigin(
        in visibleFrame: CGRect,
        calendarViewWidth: CGFloat? = nil
    ) -> CGPoint {
        let width = calendarViewWidth.flatMap { $0 > 0 ? $0 : nil } ?? MenuPopUpGeometry.fallbackMenuWidth
        return MenuPopUpGeometry.fallbackOrigin(in: visibleFrame, menuWidth: width)
    }

    // MARK: - Menu bar text & minute ticks

    static func todayInterval(for date: Date, calendar: Calendar = .autoupdatingCurrent) -> DateInterval {
        let start = calendar.startOfDay(for: date)
        let end = EventLayout.nextDay(after: start, calendar: calendar)
        return DateInterval(start: start, end: end)
    }

    /// 18×18 template calendar icon showing `date`'s day number.
    static func dayBadgeImage(for date: Date, calendar: Calendar = .autoupdatingCurrent) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let day = calendar.component(.day, from: date)
        let dayText = String(day)

        let image = NSImage(size: size, flipped: false) { _ in
            let color = NSColor.black
            color.setStroke()
            color.setFill()

            let bodyRect = NSRect(x: 1.5, y: 1.5, width: 15, height: 13.5)
            let bodyPath = NSBezierPath(roundedRect: bodyRect, xRadius: 2.5, yRadius: 2.5)
            bodyPath.lineWidth = 1.25
            bodyPath.stroke()

            NSGraphicsContext.saveGraphicsState()
            bodyPath.addClip()
            NSRect(x: 1.5, y: 11.75, width: 15, height: 3.25).fill()
            NSGraphicsContext.restoreGraphicsState()

            for x in [5.25, 11.5] {
                let post = NSBezierPath(
                    roundedRect: NSRect(x: x, y: 14.5, width: 1.25, height: 2.25),
                    xRadius: 0.6,
                    yRadius: 0.6
                )
                post.fill()
            }

            let font = NSFont.monospacedDigitSystemFont(ofSize: day >= 10 ? 8.5 : 9.0, weight: .semibold)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: color,
            ]
            let attributed = NSAttributedString(string: dayText, attributes: attributes)
            let textSize = attributed.size()
            let textOrigin = NSPoint(
                x: bodyRect.minX + (bodyRect.width - textSize.width) / 2,
                y: bodyRect.minY + (10.25 - textSize.height) / 2
            )
            attributed.draw(at: textOrigin)
            return true
        }
        image.isTemplate = true
        return image
    }

    private struct AccessibilityDateKey: Equatable {
        let day: Date
        let localeID: String
        let calendarID: Calendar.Identifier
        let timeZoneID: String
    }

    private static var cachedAccessibilityDate: (key: AccessibilityDateKey, value: String)?

    private static func formattedAccessibilityDate(
        for date: Date,
        locale: Locale = .autoupdatingCurrent,
        calendar: Calendar = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        let resolvedLocale = locale == .autoupdatingCurrent ? Locale.current : locale
        let resolvedCalendar = calendar == .autoupdatingCurrent ? Calendar.current : calendar
        let resolvedZone = timeZone == .autoupdatingCurrent ? TimeZone.current : timeZone
        let key = AccessibilityDateKey(
            day: resolvedCalendar.startOfDay(for: date),
            localeID: resolvedLocale.identifier,
            calendarID: resolvedCalendar.identifier,
            timeZoneID: resolvedZone.identifier
        )
        if let cachedAccessibilityDate, cachedAccessibilityDate.key == key {
            return cachedAccessibilityDate.value
        }
        let formatted = date.formatted(
            Date.FormatStyle(date: .complete, time: .omitted, locale: locale, calendar: calendar, timeZone: timeZone)
        )
        cachedAccessibilityDate = (key, formatted)
        return formatted
    }

    static func accessibilityLabel(
        for date: Date,
        nextEvent: NextEventSummary? = nil,
        locale: Locale = .autoupdatingCurrent,
        calendar: Calendar = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        let formattedDate = formattedAccessibilityDate(for: date, locale: locale, calendar: calendar, timeZone: timeZone)
        if let summary = nextEvent {
            return String(
                localized: "Mencal, \(summary.label), \(formattedDate)",
                comment: "VoiceOver label for the menu bar item when showing the next event: app name, next event summary, and full date"
            )
        }
        return String(
            localized: "Mencal, \(formattedDate)",
            comment: "VoiceOver label for the menu bar item: app name followed by the full date"
        )
    }

    static func labelContent(
        format: MenuBarFormat,
        now: Date,
        nextEvent: NextEventSummary?,
        isScreenLocked: Bool = false,
        locale: Locale = .autoupdatingCurrent,
        calendar: Calendar = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> (text: String, accessibilityLabel: String) {
        if format.displayMode == .nextEvent, !isScreenLocked, let nextEvent {
            return (
                nextEvent.label,
                accessibilityLabel(for: now, nextEvent: nextEvent, locale: locale, calendar: calendar, timeZone: timeZone)
            )
        }
        return (
            format.string(for: now, locale: locale, calendar: calendar, timeZone: timeZone),
            accessibilityLabel(for: now, locale: locale, calendar: calendar, timeZone: timeZone)
        )
    }

    private func syncMinuteTicks(format: MenuBarFormat? = nil, hasNextEvent: Bool? = nil) {
        let resolvedFormat = format ?? MenuBarFormat(defaults: defaults)
        if let hasNextEvent {
            self.hasNextEvent = hasNextEvent
        }
        ticker.setMinuteTicksEnabled(
            MenuBarTickPolicy.shouldTickMinutes(
                displayMode: resolvedFormat.displayMode,
                hasNextEvent: hasNextEvent ?? self.hasNextEvent,
                isMenuTracking: opening.isTracking,
                isScreenLocked: store.isScreenLocked,
                isAsleep: store.isAsleep
            )
        )
    }

    static func resolveNextEventUpdate(
        format: MenuBarFormat,
        now: Date,
        calendar: Calendar,
        isScreenLocked: Bool,
        isMenuTracking: Bool,
        isAsleep: Bool,
        access: CalendarStore.Access,
        cachedEvents: [CalendarEvent]?,
        locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> (
        nextEvent: NextEventSummary?,
        shouldLoadNextEvent: Bool,
        shouldTickMinutes: Bool,
        content: (text: String, accessibilityLabel: String)
    ) {
        let canReadNextEvent = format.displayMode == .nextEvent && !isScreenLocked && access == .granted
        let nextEvent = canReadNextEvent
            ? cachedEvents.flatMap { NextEventSummary.summarize(events: $0, now: now, calendar: calendar) }
            : nil
        let shouldLoadNextEvent = canReadNextEvent && cachedEvents == nil
        let shouldTickMinutes = MenuBarTickPolicy.shouldTickMinutes(
            displayMode: format.displayMode,
            hasNextEvent: nextEvent != nil,
            isMenuTracking: isMenuTracking,
            isScreenLocked: isScreenLocked,
            isAsleep: isAsleep
        )
        let content = labelContent(
            format: format,
            now: now,
            nextEvent: nextEvent,
            isScreenLocked: isScreenLocked,
            locale: locale,
            calendar: calendar,
            timeZone: timeZone
        )
        return (nextEvent, shouldLoadNextEvent, shouldTickMinutes, content)
    }

    private func updateLabel() {
        let format = MenuBarFormat(defaults: defaults)
        let now = ticker.now
        let calendar = Calendar.autoupdatingCurrent

        if format.displayMode == .iconOnly {
            hasNextEvent = false
            syncMinuteTicks(format: format, hasNextEvent: false)
            store.setLiveUpdatesEnabled(false)
            cancelNextEventLoad()
            guard let button = statusItem.button else { return }
            let spoken = Self.accessibilityLabel(for: now, calendar: calendar)
            if button.accessibilityLabel() != spoken { button.setAccessibilityLabel(spoken) }
            let day = calendar.component(.day, from: now)
            if button.title != "" { button.title = "" }
            if renderedIconDay != day || button.image == nil {
                button.image = Self.dayBadgeImage(for: now, calendar: calendar)
                renderedIconDay = day
                showingFallbackIcon = false
            }
            return
        }

        let interval = Self.todayInterval(for: now, calendar: calendar)
        let cached = (format.displayMode == .nextEvent && !store.isScreenLocked && store.access == .granted)
            ? store.cachedEvents(in: interval)
            : nil
        let plan = Self.resolveNextEventUpdate(
            format: format,
            now: now,
            calendar: calendar,
            isScreenLocked: store.isScreenLocked,
            isMenuTracking: opening.isTracking,
            isAsleep: store.isAsleep,
            access: store.access,
            cachedEvents: cached
        )
        if cached != nil {
            cancelNextEventLoad()
            nextEventLoad.reset()
        } else if plan.shouldLoadNextEvent {
            scheduleNextEventLoad(interval: interval)
        } else {
            cancelNextEventLoad()
        }

        hasNextEvent = plan.nextEvent != nil
        syncMinuteTicks(format: format, hasNextEvent: hasNextEvent)
        store.setLiveUpdatesEnabled(format.displayMode == .nextEvent && store.access == .granted)

        guard let button = statusItem.button else { return }
        let content = plan.content
        if button.accessibilityLabel() != content.accessibilityLabel {
            button.setAccessibilityLabel(content.accessibilityLabel)
        }
        // Only touch the button when something changed: every assignment re-lays out the item.
        if !DisplayText.isVisible(content.text) {
            guard !showingFallbackIcon || button.image == nil else { return }
            button.title = ""
            button.image = NSImage(systemSymbolName: "calendar", accessibilityDescription: "Mencal")
            renderedIconDay = nil
            showingFallbackIcon = true
        } else {
            if button.image != nil { button.image = nil }
            renderedIconDay = nil
            showingFallbackIcon = false
            if button.title != content.text { button.title = content.text }
        }
    }

    private func cancelNextEventLoad() {
        nextEventLoadTask?.cancel()
        nextEventLoadTask = nil
        nextEventLoad.cancel()
    }

    private func scheduleNextEventLoad(interval: DateInterval) {
        guard !store.isScreenLocked else { return }
        let key = NextEventLoadState.Key(interval: interval, revision: store.revision)
        guard nextEventLoad.begin(key) else { return }
        nextEventLoadTask?.cancel()
        nextEventLoadTask = Task { [weak self, store] in
            _ = await store.loadEvents(in: interval)
            guard !Task.isCancelled, let self else { return }
            self.nextEventLoad.finish(key)
            self.nextEventLoadTask = nil
            if !self.store.isScreenLocked {
                self.updateLabel()
            }
        }
    }
}

private extension OpeningStages.Stage {
    var signpostName: StaticString {
        switch self {
        case .access: "access"
        case .ticker: "ticker"
        case .calendarApp: "calendarApp"
        case .hostingView: "hostingView"
        case .layout: "layout"
        case .fittingSize: "fittingSize"
        case .menuItem: "menuItem"
        case .eventItems: "eventItems"
        case .glassCorner: "glassCorner"
        case .grayHighlight: "grayHighlight"
        case .store: "store"
        }
    }
}
