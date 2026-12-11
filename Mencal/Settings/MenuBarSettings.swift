import AppKit
import Foundation
import SwiftUI

/// Settings › Menu Bar: display mode (date, day-number icon, or next event) and date format, with
/// a live preview.
struct MenuBarSettings: View {
    @Environment(DateTicker.self) private var ticker
    @Environment(CalendarStore.self) private var store

    @AppStorage(PrefKey.displayMode) private var displayMode = PrefDefault.displayMode
    @AppStorage(PrefKey.weekdayStyle) private var weekday = PrefDefault.weekdayStyle
    @AppStorage(PrefKey.showDay) private var showDay = PrefDefault.showDay
    @AppStorage(PrefKey.monthStyle) private var month = PrefDefault.monthStyle
    @AppStorage(PrefKey.showYear) private var showYear = PrefDefault.showYear
    @AppStorage(PrefKey.useCustomFormat) private var useCustomFormat = PrefDefault.useCustomFormat
    @AppStorage(PrefKey.customFormat) private var customFormat = PrefDefault.customFormat

    @State private var loadedSnapshot: (interval: DateInterval, revision: Int, events: [CalendarEvent])?

    private var format: MenuBarFormat {
        MenuBarFormat(
            weekday: weekday,
            showDay: showDay,
            month: month,
            showYear: showYear,
            useCustomFormat: useCustomFormat,
            customFormat: customFormat,
            displayMode: displayMode
        )
    }

    private var nextEventSummary: NextEventSummary? {
        guard displayMode == .nextEvent, store.access == .granted, !store.isScreenLocked else { return nil }
        let calendar = Calendar.autoupdatingCurrent
        let interval = StatusItemController.todayInterval(for: ticker.now, calendar: calendar)
        let events: [CalendarEvent]?
        if let cached = store.cachedEvents(in: interval) {
            events = cached
        } else if let loadedSnapshot,
                  loadedSnapshot.interval == interval,
                  loadedSnapshot.revision == store.revision {
            events = loadedSnapshot.events
        } else {
            events = nil
        }
        guard let events else { return nil }
        return NextEventSummary.summarize(events: events, now: ticker.now, calendar: calendar)
    }

    private var displayFooterText: LocalizedStringResource? {
        switch displayMode {
        case .date: nil
        case .iconOnly: "Shows a calendar icon with today's day number."
        case .nextEvent: "Shows your next timed event today with a countdown, or the date when none remain."
        }
    }

    private var nextEventTaskKey: NextEventTaskKey {
        NextEventTaskKey(
            displayMode: displayMode,
            access: store.access,
            isScreenLocked: store.isScreenLocked,
            revision: store.revision,
            day: Calendar.autoupdatingCurrent.startOfDay(for: ticker.now)
        )
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Preview") {
                    previewContent
                        .font(Font(NSFont.menuBarFont(ofSize: 0) as CTFont))
                }
            }

            Section {
                Picker("Display", selection: $displayMode) {
                    ForEach(MenuBarDisplayMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            } footer: {
                if let displayFooterText {
                    Text(displayFooterText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            if displayMode == .date {
                Section {
                    Picker("Format", selection: $useCustomFormat) {
                        Text("Standard").tag(false)
                        Text("Custom").tag(true)
                    }
                    .pickerStyle(.segmented)

                    if useCustomFormat {
                        TextField("Pattern", text: $customFormat, prompt: Text(verbatim: MenuBarFormat.standard.customFormat))
                            .font(.body.monospaced())
                            .autocorrectionDisabled()
                    } else {
                        Picker("Weekday", selection: $weekday) {
                            ForEach(WeekdayStyle.allCases) { Text($0.title).tag($0) }
                        }
                        Toggle("Day of month", isOn: $showDay)
                        Picker("Month", selection: $month) {
                            ForEach(MonthStyle.allCases) { Text($0.title).tag($0) }
                        }
                        Toggle("Year", isOn: $showYear)
                    }
                } footer: {
                    Group {
                        if useCustomFormat {
                            Text("Uses Unicode date symbols, e.g. EEE (weekday), d (day), MMM (month), y (year). Names use your language; the order is as typed. Time symbols aren't kept up to date, and patterns are limited to \(MenuBarFormat.maxCustomFormatLength) characters.")
                        } else {
                            Text("Order and punctuation follow your region in System Settings › General › Language & Region.")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .settingsPane()
        .onDisappear {
            loadedSnapshot = nil
        }
        .onChange(of: store.isScreenLocked) { _, locked in
            if locked {
                loadedSnapshot = nil
            }
        }
        .task(id: nextEventTaskKey) {
            await loadTodayEventsIfNeeded()
        }
    }

    @ViewBuilder
    private var previewContent: some View {
        switch displayMode {
        case .iconOnly:
            Image(nsImage: StatusItemController.dayBadgeImage(for: ticker.now))
                .accessibilityLabel("Mencal")
        case .nextEvent:
            if let summary = nextEventSummary {
                Text(verbatim: summary.label)
            } else {
                datePreview
            }
        case .date:
            datePreview
        }
    }

    @ViewBuilder
    private var datePreview: some View {
        let preview = format.string(for: ticker.now)
        if DisplayText.isVisible(preview) {
            Text(verbatim: preview.trimmingCharacters(in: .whitespacesAndNewlines))
        } else {
            Image(systemName: "calendar")
                .accessibilityLabel("Mencal")
        }
    }

    private func loadTodayEventsIfNeeded() async {
        guard displayMode == .nextEvent, store.access == .granted, !store.isScreenLocked else {
            loadedSnapshot = nil
            return
        }
        store.applyPendingChange()
        let calendar = Calendar.autoupdatingCurrent
        let interval = StatusItemController.todayInterval(for: ticker.now, calendar: calendar)
        if let cached = store.cachedEvents(in: interval) {
            loadedSnapshot = (interval, store.revision, cached)
            return
        }
        let revision = store.revision
        let events = await store.loadEvents(in: interval)
        guard !Task.isCancelled, !store.isScreenLocked, store.revision == revision else { return }
        loadedSnapshot = (interval, revision, events)
    }

    private struct NextEventTaskKey: Equatable {
        let displayMode: MenuBarDisplayMode
        let access: CalendarStore.Access
        let isScreenLocked: Bool
        let revision: Int
        let day: Date
    }
}
