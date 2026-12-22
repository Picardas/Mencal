import Foundation
import Testing
@testable import Mencal

@Suite struct CalendarKeyboardTests {
    // MARK: - CalendarKey.from

    @Test func translatesNavigationAndControlKeyCodes() {
        #expect(CalendarKey.from(keyCode: 123, characters: nil) == .leftArrow)
        #expect(CalendarKey.from(keyCode: 124, characters: nil) == .rightArrow)
        #expect(CalendarKey.from(keyCode: 125, characters: nil) == .downArrow)
        #expect(CalendarKey.from(keyCode: 126, characters: nil) == .upArrow)
        #expect(CalendarKey.from(keyCode: 36, characters: "\r") == .returnKey)
        #expect(CalendarKey.from(keyCode: 76, characters: "\u{03}") == .returnKey)
        #expect(CalendarKey.from(keyCode: 53, characters: "\u{1b}") == .escape)
    }

    @Test func translatesPrintableCharactersLowercased() {
        #expect(CalendarKey.from(keyCode: 17, characters: "t") == .character("t"))
        #expect(CalendarKey.from(keyCode: 17, characters: "T", hasShift: true) == .character("t"))
        #expect(CalendarKey.from(keyCode: 33, characters: "[") == .character("["))
        #expect(CalendarKey.from(keyCode: 30, characters: "]") == .character("]"))
        #expect(CalendarKey.from(keyCode: 49, characters: " ") == nil)
        #expect(CalendarKey.from(keyCode: 0, characters: "a") == nil)
    }

    @Test func ignoresShortcutsWithCommandControlOrOption() {
        #expect(CalendarKey.from(keyCode: 17, characters: "t", hasCommand: true) == nil)
        #expect(CalendarKey.from(keyCode: 17, characters: "t", hasControl: true) == nil)
        #expect(CalendarKey.from(keyCode: 17, characters: "t", hasOption: true) == nil)
        #expect(CalendarKey.from(keyCode: 123, characters: nil, hasCommand: true) == nil)
        #expect(CalendarKey.from(keyCode: 53, characters: nil, hasOption: true) == nil)
        #expect(CalendarKey.from(keyCode: 36, characters: "\r", hasControl: true) == nil)
    }

    @Test func allowsOptionBracketsForNonUSLayoutsWhileRejectingOtherOptionKeys() {
        #expect(CalendarKey.from(keyCode: 23, characters: "[", hasOption: true) == .character("["))
        #expect(CalendarKey.from(keyCode: 25, characters: "]", hasOption: true) == .character("]"))
        #expect(CalendarKey.from(keyCode: 36, characters: "\r", hasOption: true) == .optionReturnKey)
        #expect(CalendarKey.from(keyCode: 76, characters: "\u{03}", hasOption: true) == .optionReturnKey)
        #expect(CalendarKey.from(keyCode: 17, characters: "t", hasOption: true) == nil)
        #expect(CalendarKey.from(keyCode: 123, characters: "", hasOption: true) == nil)
        #expect(CalendarKey.from(keyCode: 53, characters: "\u{1b}", hasOption: true) == nil)
    }

    @Test func ignoresEmptyControlAndFunctionCharacters() {
        #expect(CalendarKey.from(keyCode: 0, characters: nil) == nil)
        #expect(CalendarKey.from(keyCode: 0, characters: "") == nil)
        #expect(CalendarKey.from(keyCode: 0, characters: "ab") == nil)
        #expect(CalendarKey.from(keyCode: 48, characters: "\t") == nil)
        #expect(CalendarKey.from(keyCode: 51, characters: "\u{7f}") == nil)
        #expect(CalendarKey.from(keyCode: 116, characters: "\u{f72c}") == nil)
    }

    // MARK: - CalendarKeyboard.action

    @Test func mapsKeysInMonthZoom() {
        #expect(CalendarKeyboard.action(for: .leftArrow, zoom: .month) == .moveDay(-1))
        #expect(CalendarKeyboard.action(for: .rightArrow, zoom: .month) == .moveDay(1))
        #expect(CalendarKeyboard.action(for: .upArrow, zoom: .month) == .moveDay(-7))
        #expect(CalendarKeyboard.action(for: .downArrow, zoom: .month) == .moveDay(7))
        #expect(CalendarKeyboard.action(for: .returnKey, zoom: .month) == .openSelected)
        #expect(CalendarKeyboard.action(for: .optionReturnKey, zoom: .month) == .newEventSelected)
        #expect(CalendarKeyboard.action(for: .escape, zoom: .month) == .dismiss)
        #expect(CalendarKeyboard.action(for: .character("t"), zoom: .month) == .jumpToToday)
        #expect(CalendarKeyboard.action(for: .character("T"), zoom: .month) == .jumpToToday)
        #expect(CalendarKeyboard.action(for: .character("["), zoom: .month) == .stepPeriod(-1))
        #expect(CalendarKeyboard.action(for: .character("]"), zoom: .month) == .stepPeriod(1))
        #expect(CalendarKeyboard.action(for: .character("x"), zoom: .month) == nil)
    }

    @Test(arguments: [CalendarZoom.year, CalendarZoom.decade])
    func mapsKeysInZoomedOutPickers(zoom: CalendarZoom) {
        #expect(CalendarKeyboard.action(for: .leftArrow, zoom: zoom) == .stepPeriod(-1))
        #expect(CalendarKeyboard.action(for: .rightArrow, zoom: zoom) == .stepPeriod(1))
        #expect(CalendarKeyboard.action(for: .upArrow, zoom: zoom) == nil)
        #expect(CalendarKeyboard.action(for: .downArrow, zoom: zoom) == nil)
        #expect(CalendarKeyboard.action(for: .returnKey, zoom: zoom) == nil)
        #expect(CalendarKeyboard.action(for: .optionReturnKey, zoom: zoom) == nil)
        #expect(CalendarKeyboard.action(for: .escape, zoom: zoom) == .dismiss)
        #expect(CalendarKeyboard.action(for: .character("t"), zoom: zoom) == .jumpToToday)
        #expect(CalendarKeyboard.action(for: .character("["), zoom: zoom) == .stepPeriod(-1))
        #expect(CalendarKeyboard.action(for: .character("]"), zoom: zoom) == .stepPeriod(1))
        #expect(CalendarKeyboard.action(for: .character("a"), zoom: zoom) == nil)
    }

    // MARK: - CalendarKeyboard.moveDay

    @Test func moveDayWithinSameMonthKeepsDisplayedMonthAndNilDirection() {
        let calendar = gregorian("UTC")
        let displayedMonth = date(calendar, 2026, 3, 15)
        let selected = date(calendar, 2026, 3, 10)

        let forward = CalendarKeyboard.moveDay(from: selected, by: 1, displayedMonth: displayedMonth, calendar: calendar)
        #expect(forward.selectedDay == date(calendar, 2026, 3, 11))
        #expect(forward.displayedMonth == displayedMonth)
        #expect(forward.direction == nil)

        let downWeek = CalendarKeyboard.moveDay(from: selected, by: 7, displayedMonth: displayedMonth, calendar: calendar)
        #expect(downWeek.selectedDay == date(calendar, 2026, 3, 17))
        #expect(downWeek.displayedMonth == displayedMonth)
        #expect(downWeek.direction == nil)
    }

    @Test func moveDayCrossesForwardAndBackwardAcrossMonths() {
        let calendar = gregorian("UTC")
        let march = date(calendar, 2026, 3, 15)

        let intoApril = CalendarKeyboard.moveDay(
            from: date(calendar, 2026, 3, 31), by: 1, displayedMonth: march, calendar: calendar
        )
        #expect(intoApril.selectedDay == date(calendar, 2026, 4, 1))
        #expect(intoApril.displayedMonth == date(calendar, 2026, 4, 1))
        #expect(intoApril.direction == .forward)

        let weekIntoApril = CalendarKeyboard.moveDay(
            from: date(calendar, 2026, 3, 28), by: 7, displayedMonth: march, calendar: calendar
        )
        #expect(weekIntoApril.selectedDay == date(calendar, 2026, 4, 4))
        #expect(weekIntoApril.displayedMonth == date(calendar, 2026, 4, 1))
        #expect(weekIntoApril.direction == .forward)

        let intoFebruary = CalendarKeyboard.moveDay(
            from: date(calendar, 2026, 3, 1), by: -1, displayedMonth: march, calendar: calendar
        )
        #expect(intoFebruary.selectedDay == date(calendar, 2026, 2, 28))
        #expect(intoFebruary.displayedMonth == date(calendar, 2026, 2, 1))
        #expect(intoFebruary.direction == .backward)

        let weekIntoFebruary = CalendarKeyboard.moveDay(
            from: date(calendar, 2026, 3, 3), by: -7, displayedMonth: march, calendar: calendar
        )
        #expect(weekIntoFebruary.selectedDay == date(calendar, 2026, 2, 24))
        #expect(weekIntoFebruary.displayedMonth == date(calendar, 2026, 2, 1))
        #expect(weekIntoFebruary.direction == .backward)
    }

    @Test func moveDayCrossesYearBoundariesAndLeapDays() {
        let calendar = gregorian("UTC")

        let nextYear = CalendarKeyboard.moveDay(
            from: date(calendar, 2026, 12, 31), by: 1, displayedMonth: date(calendar, 2026, 12, 1), calendar: calendar
        )
        #expect(nextYear.selectedDay == date(calendar, 2027, 1, 1))
        #expect(nextYear.displayedMonth == date(calendar, 2027, 1, 1))
        #expect(nextYear.direction == .forward)

        let prevYear = CalendarKeyboard.moveDay(
            from: date(calendar, 2026, 1, 1), by: -1, displayedMonth: date(calendar, 2026, 1, 15), calendar: calendar
        )
        #expect(prevYear.selectedDay == date(calendar, 2025, 12, 31))
        #expect(prevYear.displayedMonth == date(calendar, 2025, 12, 1))
        #expect(prevYear.direction == .backward)

        let leapFeb = date(calendar, 2024, 2, 1)
        let ontoLeapDay = CalendarKeyboard.moveDay(
            from: date(calendar, 2024, 2, 28), by: 1, displayedMonth: leapFeb, calendar: calendar
        )
        #expect(ontoLeapDay.selectedDay == date(calendar, 2024, 2, 29))
        #expect(ontoLeapDay.direction == nil)

        let pastLeapDay = CalendarKeyboard.moveDay(
            from: date(calendar, 2024, 2, 29), by: 1, displayedMonth: leapFeb, calendar: calendar
        )
        #expect(pastLeapDay.selectedDay == date(calendar, 2024, 3, 1))
        #expect(pastLeapDay.displayedMonth == date(calendar, 2024, 3, 1))
        #expect(pastLeapDay.direction == .forward)
    }

    @Test func moveDayHandlesDSTAndNormalizesStartOfDay() {
        let calendar = gregorian("America/New_York")

        let springForward = CalendarKeyboard.moveDay(
            from: date(calendar, 2026, 3, 8, 14, 30), by: 1,
            displayedMonth: date(calendar, 2026, 3, 1), calendar: calendar
        )
        #expect(springForward.selectedDay == date(calendar, 2026, 3, 9))
        #expect(springForward.direction == nil)

        let fallBack = CalendarKeyboard.moveDay(
            from: date(calendar, 2026, 11, 1, 9, 15), by: 1,
            displayedMonth: date(calendar, 2026, 11, 1), calendar: calendar
        )
        #expect(fallBack.selectedDay == date(calendar, 2026, 11, 2))
        #expect(fallBack.direction == nil)
    }

    // MARK: - CalendarKeyBridge

    @MainActor
    @Test func bridgeIncrementsSerialAndDeliversKeyOnce() {
        let bridge = CalendarKeyBridge()
        #expect(bridge.serial == 0)
        #expect(bridge.takeKeys().isEmpty)

        bridge.send(.rightArrow)
        #expect(bridge.serial == 1)
        #expect(bridge.takeKeys() == [.rightArrow])
        #expect(bridge.takeKeys().isEmpty)

        bridge.send(.upArrow)
        let afterUp = bridge.serial
        bridge.send(.escape)
        #expect(bridge.serial > afterUp)
        #expect(bridge.takeKeys() == [.upArrow, .escape])
        #expect(bridge.takeKeys().isEmpty)
    }

    @Test func disablesNonEscapeShortcutsWhenPreferenceIsOff() {
        #expect(CalendarKeyboard.action(for: .leftArrow, zoom: .month, isEnabled: false) == nil)
        #expect(CalendarKeyboard.action(for: .rightArrow, zoom: .month, isEnabled: false) == nil)
        #expect(CalendarKeyboard.action(for: .returnKey, zoom: .month, isEnabled: false) == nil)
        #expect(CalendarKeyboard.action(for: .optionReturnKey, zoom: .month, isEnabled: false) == nil)
        #expect(CalendarKeyboard.action(for: .character("t"), zoom: .month, isEnabled: false) == nil)
        #expect(CalendarKeyboard.action(for: .character("["), zoom: .year, isEnabled: false) == nil)
        #expect(CalendarKeyboard.action(for: .escape, zoom: .month, isEnabled: false) == .dismiss)
        #expect(CalendarKeyboard.action(for: .escape, zoom: .decade, isEnabled: false) == .dismiss)
    }

    @Test func flipsHorizontalArrowsInRightToLeft() {
        #expect(CalendarKeyboard.action(for: .leftArrow, zoom: .month, isRightToLeft: true) == .moveDay(1))
        #expect(CalendarKeyboard.action(for: .rightArrow, zoom: .month, isRightToLeft: true) == .moveDay(-1))
        #expect(CalendarKeyboard.action(for: .leftArrow, zoom: .year, isRightToLeft: true) == .stepPeriod(1))
        #expect(CalendarKeyboard.action(for: .rightArrow, zoom: .year, isRightToLeft: true) == .stepPeriod(-1))
    }

    @MainActor
    @Test func preferenceDefaultsToFalseAndHonorsOverride() {
        withTestDefaults { defaults in
            #expect(!CalendarKeyboard.isEnabled(in: defaults))
            defaults.set(true, forKey: PrefKey.calendarKeyboardNavigation)
            #expect(CalendarKeyboard.isEnabled(in: defaults))
            defaults.set(false, forKey: PrefKey.calendarKeyboardNavigation)
            #expect(!CalendarKeyboard.isEnabled(in: defaults))
        }
    }

    @Test func registrationIncludesAllPreferenceDefaults() {
        let registration = PrefDefault.registration
        #expect(registration[PrefKey.displayMode] as? String == PrefDefault.displayMode.rawValue)
        #expect(registration[PrefKey.agendaRange] as? String == PrefDefault.agendaRange.rawValue)
        #expect(registration[PrefKey.calendarKeyboardNavigation] as? Bool == PrefDefault.calendarKeyboardNavigation)
        #expect(registration[PrefKey.upcomingExpanded] as? Bool == PrefDefault.upcomingExpanded)
    }
}
