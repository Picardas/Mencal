import SwiftUI

/// Closes Mencal's menu, e.g. before handing off to the calendar app.
/// StatusItemController supplies it through the environment.
struct DismissMenuAction {
    let run: () -> Void

    func callAsFunction() { run() }
}

/// Hands the selected day to StatusItemController, which supplies it
/// through the environment.
struct ShowDayEventsAction {
    let run: (DaySelection) -> Void

    func callAsFunction(_ selection: DaySelection) { run(selection) }
}

/// Opens a chosen day in the user's calendar app. Defaults to
/// `CalendarApp.current.show(day:)`; tests can supply their own via the environment.
struct OpenDayAction {
    let run: (Date) -> Void

    func callAsFunction(_ day: Date) { run(day) }
}

/// Starts a new event on a chosen day in the user's calendar app. Defaults to
/// `CalendarApp.current.newEvent(on:)`; tests can supply their own via the environment.
struct NewEventOnDayAction {
    let run: (Date) -> Void

    func callAsFunction(_ day: Date) { run(day) }
}

extension EnvironmentValues {
    @Entry var dismissMenu = DismissMenuAction(run: {})
    @Entry var showDayEvents = ShowDayEventsAction(run: { _ in })
    @Entry var openDay = OpenDayAction { CalendarApp.current.show(day: $0) }
    @Entry var newEventOnDay = NewEventOnDayAction { CalendarApp.current.newEvent(on: $0) }
    /// The region's calendar, which Mencal's calendar starts from. Production never sets it;
    /// tests do, to pin the region. (Not SwiftUI's `calendar`, which other views read too.)
    @Entry var regionCalendar = Calendar.autoupdatingCurrent
}
