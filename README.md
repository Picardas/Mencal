<p align="center">
  <img src="docs/images/app-icon.png" width="128" alt="Mencal app icon">
</p>

# Mencal

A read-only macOS menu bar calendar that shows today's date (or next event) in the menu bar and opens a native month grid and day agenda.

<p align="center">
  <img src="docs/images/menu-bar.png" width="146" alt="Mencal's date in the menu bar">
</p>

<p align="center">
  <img src="docs/images/calendar-menu.png" width="306" alt="Mencal's menu: a month calendar with today's events below">
</p>

## Features

- **Menu bar modes:** `Date` (customizable parts or Unicode format), `Icon only` (day-number badge), or `Next event` (live countdown; zero timers when no timed events remain or while closed in `Date` and `Icon only`, plus automatic sleep/lock pausing).
- **Native `NSMenu` calendar grid:** Region-aware week starts and week numbers, up to 3 calendar color dots per day, month/year/decade zoom pickers, and trackpad/wheel navigation.
- **Scannable day agenda:** Single-line rows with `Now` / `Tentative` / `Pending` pills, one-click allowlisted `Join` links for Zoom, Google Meet, Microsoft Teams, Webex, FaceTime, WhatsApp, and Discord (`https://` links open via macOS / your browser and hand off to desktop apps via Universal Links when installed; `zoommtg://`, `facetime://`, and `facetime-audio://` open their pinned apps directly), collapsible *earlier events*, lazy overflow submenu, and optional automatic `Upcoming` week.
- **Keyboard & global shortcut:** Opt-in arrow/key navigation (`T`, `[`/`]`, `Return`, `Esc`) and an optional Carbon global shortcut (no Accessibility permission required).
- **Read-only & sandboxed:** EventKit access is strictly read-only (`EventReader`), with no network entitlement and automatic cache/view-state clearing on screen lock and console switch.

## Requirements & Quick Start

- macOS 27+ and Xcode 27.2+

```bash
open Mencal.xcodeproj
```

Press `⌘R` and click **Allow Calendar Access** on first open. Fresh clones build ad-hoc signed out of the box (Debug bundle ID: `com.picardas.Mencal.debug`).

Run headless unit tests from Terminal:

```bash
Tools/test-unit.sh
```

## More Docs

- [Features & Settings](docs/features.md)
- [Architecture, Security & Signing](docs/architecture.md)
- [Security Policy](SECURITY.md)
- [Contributing](CONTRIBUTING.md)
