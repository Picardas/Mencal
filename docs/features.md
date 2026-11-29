# Features & Settings

## Menu Bar Modes & Format

- **`Date` (default):** Shows weekday, day, and short month. Each part (weekday, day, month, year) can be configured, or you can enter a custom Unicode date pattern (up to 64 characters). Order and punctuation follow **System Settings › General › Language & Region**, while names follow your language.
- **`Icon only`:** Compact calendar icon displaying today's day number.
- **`Next event`:** Shows today's upcoming or in-progress timed event with a countdown (skipping all-day events and timed events lasting a day or more, and falling back to the date when none remain) and ticks once a minute. `Date` and `Icon only` modes use zero polling timers while the menu is closed.
- **Locale & UI language:** Mencal's own UI strings are US English (`en`), while dates, numerals, and calendar systems follow your macOS Language & Region (`CFBundleAllowMixedLocalizations`), matching Calendar.app.

## Month Grid

- **Region-aware layout:** First weekday (overridable in Settings), numerals, and week numbers follow your region.
- **Markers & indicators:** Today and the selected day are highlighted like Calendar.app; up to 3 colored dots beneath a day show which calendars have events.
- **Zoom pickers:** Click the month title to pick a month, click again for a year, and once more for a decade.
- **Gestures & actions:** Two-finger horizontal swipe (honoring *Swipe between pages*) or mouse wheel steps by month, year, or decade. Double-click a day to jump to that date in Apple's Calendar (or open your chosen calendar app).

## Day Agenda

- **Event rows:** Selected-day events render as native-height `NSMenuItem` rows with single-line tail-truncated title, time, optional location, a calendar-color bar, and a neutral gray hover/press highlight so the color bar stays vivid. Declined invitations and canceled events are hidden.
- **Badges & Join links:** Pill badges mark **Now** (in-progress), **Tentative**, and **Pending** events. Allowlisted meeting URLs (`https`, `zoommtg`, `facetime`, `facetime-audio`) get a one-click **Join** button.
- **Accessibility:** With *Differentiate without color* enabled, the time line also names the calendar.
- **Caps, folding & overflow:** Today's finished events sit in a collapsible inline *earlier events* section, which stays expanded while the menu is open, even as more events finish. Up to 8 upcoming events appear inline (fewer on shorter screens so footer items stay visible), with overflow events placed in a lazy *more events* submenu (`LazySubmenu`). Expanding *earlier events* or **Upcoming** shows only as many rows as fit; the earliest finished events that don't fit move to a lazy *more earlier events* submenu above the most recent ones. Days exceeding 100 all-day or 100 timed events link to the remainder in your calendar app.
- **Upcoming week (automatic):** Enabling *Agenda › Upcoming week (automatic)* in **Settings › Calendar** adds a collapsible inline **Upcoming** section pulling up to 7 days ahead (up to 8 combined upcoming events) when viewing today with at most 2 upcoming events remaining. Each event is listed once, on the first day it appears (multi-day events already shown today aren't repeated), and the count is of distinct events.

## Keyboard Navigation & Global Shortcut

- **Opt-in calendar keyboard navigation:** Disabled by default; enable *Navigate calendar with keyboard* in **Settings › General**. Arrow keys move day by day (crossing months) or step years/decades when zoomed out (`←`/`→`), `T` jumps to Today, `[` and `]` step months/years/decades, and `Return` opens the selected day in your calendar app. `Esc` always closes the menu natively, and `Ctrl+F8` traverses menu bar items via `NSMenu`.
- **Global shortcut:** Disabled by default; configure in **Settings › General** to toggle Mencal from anywhere using public Carbon `RegisterEventHotKey` APIs—no Accessibility permission required.

## Calendar App & Settings

- **Read-only calendar integration:** Mencal never creates, modifies, or deletes events. Clicking an event or double-clicking a day jumps directly to it in Apple's Calendar; if multiple calendar apps are installed, **Settings › General › Calendar app** lets you follow *Default* (Calendar › Settings › General › Default calendar app) or pin another app (opened directly, as macOS provides no standard deep-link API for third-party apps).
- **Settings panes:** Configure menu bar mode/format, week start, week numbers, dimmed weekends, all-day events, *Agenda* range, visible calendars, open at login (when installed in `/Applications` or `~/Applications`), global shortcut, keyboard navigation, and calendar app.
- **Background app behavior:** Mencal has no Dock icon (`LSUIElement`). Choose *Settings…* in the menu or reopen Mencal from Finder or Spotlight to bring Settings forward (including on full-screen Spaces or when the menu bar item is hidden).

<p align="center">
  <img src="images/settings-general.png" width="270" alt="General settings">
  <img src="images/settings-menu-bar.png" width="270" alt="Menu Bar settings">
  <img src="images/settings-calendar.png" width="270" alt="Calendar settings">
</p>
