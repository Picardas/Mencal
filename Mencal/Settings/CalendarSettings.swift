import SwiftUI

/// Settings › Calendar: week start, week numbers, weekends, all-day events, and which calendars
/// show.
struct CalendarSettings: View {
    static let minHeight: CGFloat = 340
    static let idealHeight: CGFloat = 480
    static let maxHeight: CGFloat = 900

    private let defaults: UserDefaults

    @Environment(CalendarStore.self) private var store

    @AppStorage(PrefKey.showWeekNumbers) private var showWeekNumbers = PrefDefault.showWeekNumbers
    @AppStorage(PrefKey.firstWeekday) private var firstWeekday = PrefDefault.firstWeekday
    @AppStorage(PrefKey.dimWeekends) private var dimWeekends = PrefDefault.dimWeekends
    @AppStorage(PrefKey.showAllDayEvents) private var showAllDayEvents = PrefDefault.showAllDayEvents
    @AppStorage(PrefKey.agendaRange) private var agendaRange = PrefDefault.agendaRange

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var body: some View {
        Form {
            Section("Display") {
                Picker("Week starts on", selection: $firstWeekday) {
                    Text("Region Default (\(regionWeekdayName))").tag(PrefDefault.firstWeekday)
                    Divider()
                    ForEach(1...7, id: \.self) { weekday in
                        Text(Calendar.autoupdatingCurrent.standaloneWeekdaySymbols[weekday - 1]).tag(weekday)
                    }
                }
                Toggle("Show week numbers", isOn: $showWeekNumbers)
                Toggle("Dim weekends", isOn: $dimWeekends)
                Toggle(isOn: $showAllDayEvents) {
                    Text("Show all-day events")
                    Text("Includes events lasting 24 hours or more.")
                }
                Picker("Agenda", selection: $agendaRange) {
                    ForEach(AgendaRangeMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .onChange(of: agendaRange) { _, newValue in
                    AgendaRange.syncUpcomingExpanded(for: newValue, defaults: defaults)
                }
            }

            calendarsSections
        }
        .formStyle(.grouped)
        // Resizable vertically; the calendar list can be long, so it scrolls.
        .frame(
            minWidth: SettingsPane.width, idealWidth: SettingsPane.width, maxWidth: SettingsPane.width,
            minHeight: Self.minHeight, idealHeight: Self.idealHeight, maxHeight: Self.maxHeight
        )
        // Access can be turned on in System Settings while this window is open.
        .onAppear {
            store.refreshAccess()
            store.settingsDidAppear()
        }
        .onDisappear { store.settingsDidDisappear() }
        // Read off the main thread, once per change to the calendars (not per toggle); the list
        // shown stays until the new one is in.
        .task(id: store.calendarsRevision) { await store.loadCalendarList() }
        .task {
            for await _ in NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification) {
                store.refreshAccess()
            }
        }
    }

    @ViewBuilder
    private var calendarsSections: some View {
        switch store.access {
        case .granted:
            let calendars = store.calendarList
            let groups = Self.sections(calendars)
            let hiddenIDs = store.hiddenIDs(among: calendars)
            if groups.isEmpty, store.hasLoadedCalendarList {
                Section("Calendars") {
                    Text("No calendars found.").foregroundStyle(.secondary)
                }
            } else if !calendars.isEmpty {
                Section {
                    LabeledContent("Calendars") {
                        HStack {
                            Button("Show All") { store.setHidden(false, for: calendars) }
                                .disabled(hiddenIDs.isEmpty)
                            Button("Hide All") { store.setHidden(true, for: calendars) }
                                .disabled(calendars.allSatisfy { hiddenIDs.contains($0.id) })
                        }
                    }
                }
            }
            // One section per account, like Calendar's sidebar; two accounts with one name are two.
            ForEach(groups, id: \.key) { group in
                Section(group.account) {
                    ForEach(group.calendars) { calendar in
                        Toggle(isOn: isVisible(calendar, hiddenIDs: hiddenIDs)) {
                            Label {
                                Text(calendar.title)
                            } icon: {
                                Circle()
                                    .fill(Color(cgColor: calendar.color))
                                    .frame(width: 10, height: 10)
                            }
                        }
                    }
                }
            }
        case .notDetermined:
            Section("Calendars") {
                LabeledContent("Calendar access") {
                    Button("Allow Access") {
                        NSApp.activate()
                        store.requestAccess()
                    }
                }
            }
        case .denied:
            Section("Calendars") {
                LabeledContent("Calendar access is turned off") {
                    Button("Open Privacy Settings") { SystemSettings.openCalendarPrivacy() }
                }
            }
        case .writeOnly:
            Section("Calendars") {
                LabeledContent {
                    Button("Open Privacy Settings") { SystemSettings.openCalendarPrivacy() }
                } label: {
                    Text("Calendar access is Add Events Only")
                    Text("Mencal needs Full Access to show events.")
                }
            }
        case .restricted:
            Section("Calendars") {
                Text("Calendar access is managed by your administrator.").foregroundStyle(.secondary)
            }
        }
    }

    private var regionWeekdayName: String {
        let calendar = Calendar.autoupdatingCurrent
        return calendar.standaloneWeekdaySymbols[calendar.firstWeekday - 1]
    }

    /// Whether selecting `agendaRange` should expand the inline Upcoming section.
    static func shouldExpandUpcoming(for agendaRange: AgendaRangeMode) -> Bool {
        agendaRange == .upcomingWeek
    }

    /// Calendars in one section per account (by its identifier, titled with its name), in the
    /// store's order, which keeps each account's calendars together.
    static func sections(_ calendars: [CalendarInfo]) -> [(key: String, account: String, calendars: [CalendarInfo])] {
        var groups: [(key: String, account: String, calendars: [CalendarInfo])] = []
        for calendar in calendars {
            let account = DisplayText.isVisible(calendar.account) ? calendar.account : String(localized: "Other")
            // The account's identifier and display name: unique, even for calendars without an account.
            let key = calendar.identity.sourceID + "\u{1F}" + account
            if groups.last?.key == key {
                groups[groups.count - 1].calendars.append(calendar)
            } else {
                groups.append((key, account, [calendar]))
            }
        }
        return groups
    }

    private func isVisible(_ calendar: CalendarInfo, hiddenIDs: Set<String>) -> Binding<Bool> {
        Binding(
            get: { !hiddenIDs.contains(calendar.id) },
            set: { store.setHidden(!$0, for: calendar) }
        )
    }
}
