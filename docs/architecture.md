# Architecture, Security & Signing

## Signing & Builds

- **Bundle IDs:** Debug builds use `"Mencal Debug"` (`com.picardas.Mencal.debug`) so settings and calendar permissions stay separate from an installed Release build (`com.picardas.Mencal`). Release sets `CODE_SIGN_INJECT_BASE_ENTITLEMENTS = NO` so `get-task-allow` never ships.
- **Local signing:** `Config/Mencal.xcconfig` defaults to ad-hoc signing so fresh clones build without configuration. To sign with your team, create git-ignored `Config/Local.xcconfig` with `CODE_SIGN_STYLE = Manual`, `CODE_SIGN_IDENTITY` (`Apple Development` or `Developer ID Application`), and `DEVELOPMENT_TEAM`.

## Design Notes

- **`NSMenu` with guarded macOS 27 hooks:** `StatusItemController` presents a standard `NSMenu` hosting SwiftUI `CalendarMenuView` inside `CalendarHostingView` above native/custom `NSMenuItem` agenda rows (`DayEventMenuItems`, `MenuEventViews`, `LazySubmenu`). Three macOS 27 hooks (`MenuGlassCorner`, `MenuGrayHighlight`, `MenuCornerAlignment`) match Apple's Control Center / Wi‑Fi panels; because of them, Mencal is distributed directly rather than via the Mac App Store. The global shortcut uses public Carbon `InstallEventHandler` and `RegisterEventHotKey` APIs with no Accessibility permission.
- **Corner-aligned menu bar placement:** `StatusItemController` attaches `menu` directly via `statusItem.menu = menu` (so macOS handles native menu-bar gliding between extras, `Ctrl+F8` keyboard traversal, native status-bar pill highlight, and native vertical spacing). It implements public `NSMenuDelegate.confinementRect(for:on:)` (`MenuPopUpGeometry.confinementRect`) and pairs it with `MenuCornerAlignment` (`MenuPopUpGeometry.statusBarPositioningRect`), which adjusts `NSContextMenuImpl.presentationContext.positioningRect` so AppKit's status-bar PullDown layout aligns top-left natively when fitting and flips top-right flush to the status button's trailing corner otherwise — preserving alignment across dynamic disclosure resizes. Enforced by `MenuPopUpGeometryTests`, `MenuCornerAlignmentTests`, and `StatusItemControllerTests`.
- **Read-only by construction:** Every EventKit read goes through `EventReader`, an actor on a serial `DispatchSerialQueue` (`CalendarStore` checks `EKEventStore.authorizationStatus(for:)`, maps access status, and manages caching/reconciliation). It uses read APIs only and returns value copies (`CalendarInfo`, `CalendarEvent`).
- **Energy, minute ticks & screen-lock clearing:** `Date` and `Icon only` modes use zero polling timers while closed: `DateTicker` updates only on system day/clock/time-zone/locale changes, wake, and menu open. Minute ticks run only in `Next event` mode or while tracking (`opening.isTracking`). Reopening on unchanged calendars reads nothing; other months and lookahead windows read off the main thread. Syncs while nothing is shown set `hasPendingChange`; while the menu, the Calendar settings pane, or `Next event` mode is showing, changes are debounced (300 ms) and applied live; screen lock and memory pressure clear cached events; the calendar view (`MenuOpeningState`) and settings window release when closed.
- **Menu sizing:** `CalendarMenuView` is built fresh per opening, measured at `fittingSize`, and pinned at that size while open (`MenuOpeningState`); native `NSMenuItem` agenda rows resize naturally as days or disclosures change, and expanding a disclosure fits its rows to the screen's remaining height (`MenuAgendaSession`) so the footer stays visible.
- **Hostile feeds & `HiddenCalendars`:** `DisplayText` flattens feed text to one line, strips bidi embeddings, overrides, and isolates and invisible formatting scalars (keeping only joiners directly after a visible character and single direction marks), and caps at `200` Unicode scalars before storage, rendering everything as plain text. `MeetingLink` strictly validates **Join** URLs. `EventLayout` groups occurrences by binary search and caps each day at 100 all-day and 100 timed events. `HiddenCalendars` remembers hidden calendars by identifier plus salted CryptoKit hashes of account/title, adopting orphaned records only on a unique unclaimed match.
- **Sandbox & localization:** App Sandbox and Hardened Runtime with only `com.apple.security.personal-information.calendars` (no network entitlement). `CFBundleAllowMixedLocalizations` in `Config/Mencal-Info.plist` keeps UI strings in US English (`Localizable.xcstrings`) while macOS supplies user-locale dates and calendar systems.

## Private AppKit Hooks

All three hooks are gated to macOS 27 (`supportedMajors = 27...27`, approved 22 November 2026) and fall back to AppKit defaults if any guard fails:

| Hook | What it does | Guards |
|---|---|---|
| `MenuGlassCorner` | Sets menu corner radius to `16` pt instead of `12` pt | Targets `NSGlassEffectView` inside `AppKit._NSGlassEffectWindow` only when `!isVisible && hasParent` and still at `12` pt (traced on macOS 27.2) |
| `MenuGrayHighlight` | Uses neutral gray row highlight so calendar color bars keep their color | Verifies `NSMenu._cocoaImplIfExists` and `NSContextMenuImpl.presentationOptions` / `setPresentationOptions:` encodings via `ObjCSignature` before setting bit `2` (`unemphasizedHighlight`, traced on macOS 27.2.1) |
| `MenuCornerAlignment` | Corner-flips status-bar PullDown menus to the button's trailing edge when overflowing | Verifies `NSMenu._cocoaImplIfExists`, the `NSContextMenuImpl` class before reading `presentationContext`, then the `NSMenuContext` class and the `presentationContext` / `setPositioningRect:` encodings via `ObjCSignature` before writing button-local `positioningRect` (traced on macOS 27.2.1) |

## Kill Switches

All three hooks are enabled by default. Because Mencal is sandboxed, macOS 27 refuses plain `defaults write com.picardas.Mencal …`; disable any hook for one launch via launch arguments or persistently in Mencal's container (with Mencal quit):

| Key | Build | Off for one launch | Off for good | Undo |
|---|---|---|---|---|
| `menu.disableGlassCorner` | Release | `open -b com.picardas.Mencal --args -menu.disableGlassCorner YES` | `defaults write ~/Library/Containers/com.picardas.Mencal/Data/Library/Preferences/com.picardas.Mencal menu.disableGlassCorner -bool YES` | `defaults delete ~/Library/Containers/com.picardas.Mencal/Data/Library/Preferences/com.picardas.Mencal menu.disableGlassCorner` |
| `menu.disableGlassCorner` | Debug | `open -b com.picardas.Mencal.debug --args -menu.disableGlassCorner YES` | `defaults write ~/Library/Containers/com.picardas.Mencal.debug/Data/Library/Preferences/com.picardas.Mencal.debug menu.disableGlassCorner -bool YES` | `defaults delete ~/Library/Containers/com.picardas.Mencal.debug/Data/Library/Preferences/com.picardas.Mencal.debug menu.disableGlassCorner` |
| `menu.disableGrayHighlight` | Release | `open -b com.picardas.Mencal --args -menu.disableGrayHighlight YES` | `defaults write ~/Library/Containers/com.picardas.Mencal/Data/Library/Preferences/com.picardas.Mencal menu.disableGrayHighlight -bool YES` | `defaults delete ~/Library/Containers/com.picardas.Mencal/Data/Library/Preferences/com.picardas.Mencal menu.disableGrayHighlight` |
| `menu.disableGrayHighlight` | Debug | `open -b com.picardas.Mencal.debug --args -menu.disableGrayHighlight YES` | `defaults write ~/Library/Containers/com.picardas.Mencal.debug/Data/Library/Preferences/com.picardas.Mencal.debug menu.disableGrayHighlight -bool YES` | `defaults delete ~/Library/Containers/com.picardas.Mencal.debug/Data/Library/Preferences/com.picardas.Mencal.debug menu.disableGrayHighlight` |
| `menu.disableCornerAlignment` | Release | `open -b com.picardas.Mencal --args -menu.disableCornerAlignment YES` | `defaults write ~/Library/Containers/com.picardas.Mencal/Data/Library/Preferences/com.picardas.Mencal menu.disableCornerAlignment -bool YES` | `defaults delete ~/Library/Containers/com.picardas.Mencal/Data/Library/Preferences/com.picardas.Mencal menu.disableCornerAlignment` |
| `menu.disableCornerAlignment` | Debug | `open -b com.picardas.Mencal.debug --args -menu.disableCornerAlignment YES` | `defaults write ~/Library/Containers/com.picardas.Mencal.debug/Data/Library/Preferences/com.picardas.Mencal.debug menu.disableCornerAlignment -bool YES` | `defaults delete ~/Library/Containers/com.picardas.Mencal.debug/Data/Library/Preferences/com.picardas.Mencal.debug menu.disableCornerAlignment` |

## Testing & Logging

- **Headless unit tests (SwiftPM):** `Tools/test-unit.sh` builds all of `Mencal/` except the `@main` entry point (`App/MencalMain.swift`) as a library and runs every `MencalTests` suite (Swift Testing), the AppKit and SwiftUI ones included, without building the app. `Tools/harness/link.sh` can still list a suite in `APP_ONLY` if it ever needs the app; none does.
- **App-hosted tests:** `Tools/test-app.sh` (or open `Mencal.xcodeproj` and press `⌘U`) runs the same suites inside the built Mencal.app, which also checks the built bundle, such as its Info.plist. No test opens a window on screen, creates a menu bar item, or activates the app: test windows are never ordered in, and Settings' bring-forward step is injected.
- **Synthetic fixtures:** Import `.ics` test calendars from [Tools/fixtures/calendars/README.md](../Tools/fixtures/calendars/README.md).
- **Unified logging:** `log stream --level info --predicate 'subsystem == "com.picardas.Mencal"'`

## Project Layout

```text
Mencal/
  App/            Entry point, app delegate, key-equivalent main menu
  Model/          Pure Foundation types: events, cache, hidden calendars, date/agenda logic,
                  keyboard navigation, shortcut prefs, menu bar format/summary, text/link safety
  System/         EventKit, AppKit, Carbon, System Settings boundary, guarded private hooks, logging
  Menu/           Status item, NSMenu, event items, disclosures, lazy submenus, swipe/scroll view
  Views/          SwiftUI month grid, month/year/decade pickers, header, access prompt, motion
  Settings/       Toolbar-tab Settings window and panes
  Localizable.xcstrings / Mencal.entitlements / PrivacyInfo.xcprivacy / AppIcon.icon/
MencalTests/      Swift Testing unit tests, one file per type; helpers in TestSupport.swift
Config/           Mencal-Info.plist, Mencal.xcconfig (Local.xcconfig is git-ignored)
Tools/            SwiftPM test harness, .ics fixture generator, test-app.sh, test-unit.sh
docs/             Documentation and screenshots (docs/images/)
```
