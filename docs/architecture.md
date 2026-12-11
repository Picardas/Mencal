# Architecture, Security & Signing

## Project Layout

- `Mencal/App/` — `AppDelegate`, `MainMenu`, and `@main` entry (`MencalMain`).
- `Mencal/Menu/` — `StatusItemController`, `MenuAgendaSession`, `MenuOpeningState`, `DayEventMenuItems`, `MenuEventViews`, `BarImages`, `TextFitter`, `CalendarHostingView`.
- `Mencal/Model/` — Pure Foundation / Swift `nonisolated Sendable` value types (`EventLayout`, `EventRecord`, `CalendarEvent`, `DayAgendaLogic`, `DisplayText`, `MeetingLink`, `AgendaRange`, `NextEventSummary`, `CalendarNavigation`, `CalendarKeyboard`, `MenuBarFormat`, `MenuKeyRouting`, `MenuPopUpGeometry`, `HiddenCalendars`, `HotKeyPreference`, `Preferences`, `Periods`, `EventFetchPlan`, `OpeningStages`).
- `Mencal/Views/` — SwiftUI menu calendar (`CalendarMenuView`, `MonthGrid`, `PeriodGrid`, `MenuActions`).
- `Mencal/Settings/` — Settings window and panes (`SettingsWindowController`, `GeneralSettings`, `MenuBarSettings`, `CalendarSettings`).
- `Mencal/System/` — `EventReader`, `CalendarStore`, `DateTicker`, `CalendarApp`, `CalendarAppChoices`, `GlobalHotKey`, and guarded AppKit menu tweaks (`MenuAppearanceTweaks`).
- `Config/` & `Tools/` — Build/signing `Mencal.xcconfig`, `Info.plist`, SwiftPM test harness (`Tools/test-unit.sh`, `Tools/harness/link.sh`), and Xcode UI/TSan runner (`Tools/test-app.sh`).

## Concurrency & Power

- Swift 6 builds use `@MainActor` default isolation with `MemberImportVisibility`, `NonisolatedNonsendingByDefault`, and `InferIsolatedConformances`.
- `EventReader` runs all EventKit reads on one serial `DispatchSerialQueue`, honors `Task.isCancelled`, and returns immutable value copies.
- `CalendarStore` clears caches on screen lock, console switch (`sessionDidResignActiveNotification`), and critical memory pressure; `DateTicker` cancels minute timers on sleep, lock, or when `.nextEvent` has no active event. LaunchServices discovery in `CalendarAppChoices` runs off the main actor.

## Guarded AppKit Hooks (`Mencal/System/MenuAppearanceTweaks.swift`)

Three non-swizzled macOS 27 (`27...27`) refinements fall back cleanly to standard AppKit behavior if any runtime check fails:

- `MenuGlassCorner`: Sets `16 pt` corner radius on opening `_NSGlassEffectWindow` panels.
- `MenuGrayHighlight`: Enables `unemphasizedHighlight` on `NSContextMenuImpl` after verifying Objective-C encodings (`ObjCSignature`).
- `MenuCornerAlignment`: Calls `NSMenuContext.setPositioningRect:` directly after `ObjCSignature` validation when overflow occurs.

## Kill Switches

Disable any hook in the sandbox container preferences plist or via launch arguments:

```bash
defaults write ~/Library/Containers/com.picardas.Mencal/Data/Library/Preferences/com.picardas.Mencal <key> -bool true
# or launch with:
open -b com.picardas.Mencal --args -<key> YES
```

Keys: `menu.disableGlassCorner`, `menu.disableGrayHighlight`, `menu.disableCornerAlignment`.

## Build, Test & Signing

- **Signing:** Ad-hoc local signing works out of the box (`Config/Mencal.xcconfig`); set team signing in git-ignored `Config/Local.xcconfig`.
- **Unit tests:** `Tools/test-unit.sh` links `Mencal/` (except `@main`) and `MencalTests/` via `Tools/harness/link.sh` and runs `swift test`.
- **App / TSan tests:** `Tools/test-app.sh` (`--tsan` for Thread Sanitizer) runs `xcodebuild test` in the sandboxed app host.
- **Test safety rules:** Tests run headless and in parallel. Use `NSApplication.shared` rather than `NSApp`, and `withTestDefaults` (`MencalTests/TestSupport.swift`) rather than `UserDefaults.standard`. Tests must **never** instantiate `NSStatusBar.system.statusItem`, open visible windows, activate `NSApp`, or read live EventKit calendars.
