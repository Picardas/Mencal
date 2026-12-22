# Features & Settings

## Menu Bar Modes & Format

- **`Date` (default):** Shows weekday, day, and short month. Configure individual parts or enter a custom Unicode date pattern (up to 64 characters); order and punctuation follow **System Settings › General › Language & Region**.
- **`Icon only`:** Compact calendar icon displaying today's day number.
- **`Next event`:** Shows today's upcoming or in-progress timed event with a countdown (skipping all-day events and events lasting 24 hours or more, and falling back to the date when none remain). Minute updates run only while an active countdown is visible or the menu is open, pausing on sleep and screen lock; `Date` and `Icon only` use zero timers while closed.
- **Locale & UI language:** App copy is US English (`en`), while dates, numerals, and calendar systems follow macOS Language & Region (`CFBundleAllowMixedLocalizations`).

## Month Grid

- **Region-aware layout:** First weekday (overridable in Settings), numerals, and week numbers follow your region.
- **Markers & dots:** Today and the selected day match Calendar.app; up to 3 colored dots beneath a day indicate calendars with events.
- **Zoom & navigation:** Click the month title to zoom out to months, years, and decades. Swipe horizontally or scroll to step; double-click a day to open it in Day view in Apple's Calendar (or open your chosen calendar app), or Option-double-click a day to start a new event there.

## Day Agenda

- **Event rows:** Selected-day events render as native `NSMenuItem` rows with tail-truncated title, time, optional location, a calendar-color bar, and a neutral highlight that keeps the bar vivid. Declined invitations and canceled events are hidden.
- **Badges & Join links:** Pill badges mark **Now**, **Tentative**, and **Pending** events. Allowlisted meeting links surface a one-click **Join** button for 7 providers:
  - **Zoom:** `zoom.us`, `zoom.com`, `zoomgov.com`, `zoommtg://`
  - **Google Meet:** `meet.google.com`
  - **Microsoft Teams:** `teams.microsoft.com`, `teams.live.com`, `teams.microsoft.us`
  - **Webex:** `webex.com`
  - **FaceTime:** `facetime.apple.com/join…`, `facetime://`, `facetime-audio://`
  - **WhatsApp:** `call.whatsapp.com`
  - **Discord:** `discord.com/events/…`, `discord.com/channels/…`, `discord.com/invite/…`, `discord.gg/…`

  `https://` links open through macOS / your default browser (which hands off to desktop apps via Universal Links when installed, or joins in the browser), while `zoommtg://`, `facetime://`, and `facetime-audio://` open their pinned macOS apps directly.
- **Accessibility:** With *Differentiate without color* enabled, today's rows append the calendar name to the time line, while **Upcoming** rows expand slightly (`38 pt` vs `28 pt`) to add a dedicated second line naming the calendar.
- **Folding & caps:** Finished events collapse into an inline *earlier events* section (staying expanded while open). Up to 8 upcoming events appear inline on today's agenda (fewer on short screens so footer items stay visible), with remaining events in a lazy *more events* submenu; days over 100 all-day or 100 timed events link to your calendar app.
- **Upcoming week (automatic):** In **Settings › Calendar**, *Agenda › Upcoming week (automatic)* adds a collapsible **Upcoming** section pulling all events up to 7 days ahead when viewing today with at most 2 events left, showing them inline and scrolling smoothly inside the menu whenever they exceed the remaining screen height so footer items stay visible. Multi-day events are listed once, on their first visible day.

## Keyboard Navigation & Global Shortcut

- **Calendar keyboard navigation (off by default):** Enable *Navigate calendar with keyboard* in **Settings › General** to move with arrow keys, jump to Today (`T`), step months/years/decades (`[`/`]`), open the selected day (`Return`), or start a new event on the selected day (`⌥Return`). `Esc` closes the menu; `Ctrl+F8` enters the menu bar via `NSMenu`.
- **Global shortcut (off by default):** Uses Carbon `RegisterEventHotKey` without requiring Accessibility permission and is blocked while the screen is locked.

## Calendar App & Settings

- **Read-only integration:** Mencal never creates, modifies, or deletes events. Selecting an event or day deep-links into Apple's Calendar (opening a day in Day view), or opens another chosen calendar app directly. Option-double-clicking a day, pressing `⌥Return` with keyboard navigation, or holding Option on *Open Calendar* hands a temporary `.ics` template to Apple's Calendar or any `.ics`-capable default calendar app to start a new event while keeping Mencal strictly read-only.
- **Settings & background behavior:** Runs without a Dock icon (`LSUIElement`); open Settings from the menu or by reopening Mencal in Finder/Spotlight. In-memory caches and cached view snapshots clear automatically on screen lock.

<p align="center">
  <img src="images/settings-general.png" width="270" alt="General settings">
  <img src="images/settings-menu-bar.png" width="270" alt="Menu Bar settings">
  <img src="images/settings-calendar.png" width="270" alt="Calendar settings">
</p>
