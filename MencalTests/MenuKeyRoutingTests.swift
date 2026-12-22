import Testing
@testable import Mencal

@Suite struct MenuKeyRoutingTests {
    @Test func highlightedDisclosureActivatesOnReturnKeypadEnterAndSpaceEvenWhenCalendarKeyboardDisabled() {
        for (keyCode, chars) in [(UInt16(36), "\r"), (UInt16(76), "\u{03}"), (UInt16(49), " ")] {
            let decision = MenuKeyRouting.decide(
                keyCode: keyCode,
                characters: chars,
                hasCommand: false,
                hasControl: false,
                hasOption: false,
                highlighted: .disclosure,
                calendarKeyboardEnabled: false,
                zoom: .month,
                isRightToLeft: false
            )
            #expect(decision == .toggleDisclosure)
        }

        // Modifiers prevent custom disclosure activation.
        #expect(MenuKeyRouting.decide(
            keyCode: 36,
            characters: "\r",
            hasCommand: true,
            hasControl: false,
            hasOption: false,
            highlighted: .disclosure,
            calendarKeyboardEnabled: true,
            zoom: .month,
            isRightToLeft: false
        ) == .passToMenu)
    }

    @Test func highlightedEventRowActivatesOnReturnAndKeypadEnterOnly() {
        for (keyCode, chars) in [(UInt16(36), "\r"), (UInt16(76), "\u{03}")] {
            let decision = MenuKeyRouting.decide(
                keyCode: keyCode,
                characters: chars,
                hasCommand: false,
                hasControl: false,
                hasOption: false,
                highlighted: .eventRow,
                calendarKeyboardEnabled: false,
                zoom: .month,
                isRightToLeft: false
            )
            #expect(decision == .openEvent)
        }

        // Space does not open an event row.
        #expect(MenuKeyRouting.decide(
            keyCode: 49,
            characters: " ",
            hasCommand: false,
            hasControl: false,
            hasOption: false,
            highlighted: .eventRow,
            calendarKeyboardEnabled: true,
            zoom: .month,
            isRightToLeft: false
        ) == .passToMenu)
    }

    @Test func disabledCalendarKeyboardPassesNavigationThroughWhenNoCustomRowIsActivated() {
        #expect(MenuKeyRouting.decide(
            keyCode: 124,
            characters: nil,
            hasCommand: false,
            hasControl: false,
            hasOption: false,
            highlighted: .none,
            calendarKeyboardEnabled: false,
            zoom: .month,
            isRightToLeft: false
        ) == .passToMenu)

        #expect(MenuKeyRouting.decide(
            keyCode: 36,
            characters: "\r",
            hasCommand: false,
            hasControl: false,
            hasOption: false,
            highlighted: .none,
            calendarKeyboardEnabled: false,
            zoom: .month,
            isRightToLeft: false
        ) == .passToMenu)
    }

    @Test func highlightedItemRespectsMenuNavigationAndSubmenuOwnership() {
        // Vertical arrows, Return, and Escape always pass to the menu when any item is highlighted.
        for kind in [
            MenuKeyRouting.HighlightedItemKind.disclosure,
            .eventRow,
            .nativeItem(hasSubmenu: false),
            .nativeItem(hasSubmenu: true),
        ] {
            for (keyCode, chars) in [(UInt16(125), nil as String?), (UInt16(126), nil), (UInt16(53), "\u{1b}")] {
                #expect(MenuKeyRouting.decide(
                    keyCode: keyCode,
                    characters: chars,
                    hasCommand: false,
                    hasControl: false,
                    hasOption: false,
                    highlighted: kind,
                    calendarKeyboardEnabled: true,
                    zoom: .month,
                    isRightToLeft: false
                ) == .passToMenu)
            }
        }

        // Native items still own Return.
        #expect(MenuKeyRouting.decide(
            keyCode: 36,
            characters: "\r",
            hasCommand: false,
            hasControl: false,
            hasOption: false,
            highlighted: .nativeItem(hasSubmenu: false),
            calendarKeyboardEnabled: true,
            zoom: .month,
            isRightToLeft: false
        ) == .passToMenu)

        // Submenu items keep left/right/character keys so submenus can open/close.
        #expect(MenuKeyRouting.decide(
            keyCode: 124,
            characters: nil,
            hasCommand: false,
            hasControl: false,
            hasOption: false,
            highlighted: .nativeItem(hasSubmenu: true),
            calendarKeyboardEnabled: true,
            zoom: .month,
            isRightToLeft: false
        ) == .passToMenu)
        #expect(MenuKeyRouting.decide(
            keyCode: 17,
            characters: "t",
            hasCommand: false,
            hasControl: false,
            hasOption: false,
            highlighted: .nativeItem(hasSubmenu: true),
            calendarKeyboardEnabled: true,
            zoom: .month,
            isRightToLeft: false
        ) == .passToMenu)

        // Non-submenu highlighted rows still route left/right and "t" to the calendar when enabled.
        #expect(MenuKeyRouting.decide(
            keyCode: 124,
            characters: nil,
            hasCommand: false,
            hasControl: false,
            hasOption: false,
            highlighted: .disclosure,
            calendarKeyboardEnabled: true,
            zoom: .month,
            isRightToLeft: false
        ) == .sendToCalendar(.rightArrow))
        #expect(MenuKeyRouting.decide(
            keyCode: 17,
            characters: "t",
            hasCommand: false,
            hasControl: false,
            hasOption: false,
            highlighted: .nativeItem(hasSubmenu: false),
            calendarKeyboardEnabled: true,
            zoom: .month,
            isRightToLeft: false
        ) == .sendToCalendar(.character("t")))
    }

    @Test func unhighlightedMenuRoutesValidCalendarKeysAndPassesEscapeAndZoomMismatches() {
        #expect(MenuKeyRouting.decide(
            keyCode: 53,
            characters: "\u{1b}",
            hasCommand: false,
            hasControl: false,
            hasOption: false,
            highlighted: .none,
            calendarKeyboardEnabled: true,
            zoom: .month,
            isRightToLeft: false
        ) == .passToMenu)

        #expect(MenuKeyRouting.decide(
            keyCode: 123,
            characters: nil,
            hasCommand: false,
            hasControl: false,
            hasOption: false,
            highlighted: .none,
            calendarKeyboardEnabled: true,
            zoom: .month,
            isRightToLeft: true
        ) == .sendToCalendar(.leftArrow))

        #expect(MenuKeyRouting.decide(
            keyCode: 23,
            characters: "[",
            hasCommand: false,
            hasControl: false,
            hasOption: true,
            highlighted: .none,
            calendarKeyboardEnabled: true,
            zoom: .month,
            isRightToLeft: false
        ) == .sendToCalendar(.character("[")))

        // Up/Down/Return have no action in zoomed-out pickers, so they pass to the menu.
        #expect(MenuKeyRouting.decide(
            keyCode: 125,
            characters: nil,
            hasCommand: false,
            hasControl: false,
            hasOption: false,
            highlighted: .none,
            calendarKeyboardEnabled: true,
            zoom: .year,
            isRightToLeft: false
        ) == .passToMenu)
        #expect(MenuKeyRouting.decide(
            keyCode: 36,
            characters: "\r",
            hasCommand: false,
            hasControl: false,
            hasOption: false,
            highlighted: .none,
            calendarKeyboardEnabled: true,
            zoom: .decade,
            isRightToLeft: false
        ) == .passToMenu)
        #expect(MenuKeyRouting.decide(
            keyCode: 36,
            characters: "\r",
            hasCommand: false,
            hasControl: false,
            hasOption: false,
            highlighted: .none,
            calendarKeyboardEnabled: true,
            zoom: .month,
            isRightToLeft: false
        ) == .sendToCalendar(.returnKey))

        // Option-Return creates a new event when unhighlighted in month zoom,
        // and passes through when an item is highlighted or calendar keyboard nav is disabled.
        #expect(MenuKeyRouting.decide(
            keyCode: 36,
            characters: "\r",
            hasCommand: false,
            hasControl: false,
            hasOption: true,
            highlighted: .none,
            calendarKeyboardEnabled: true,
            zoom: .month,
            isRightToLeft: false
        ) == .sendToCalendar(.optionReturnKey))
        #expect(MenuKeyRouting.decide(
            keyCode: 36,
            characters: "\r",
            hasCommand: false,
            hasControl: false,
            hasOption: true,
            highlighted: .nativeItem(hasSubmenu: false),
            calendarKeyboardEnabled: true,
            zoom: .month,
            isRightToLeft: false
        ) == .passToMenu)
        #expect(MenuKeyRouting.decide(
            keyCode: 36,
            characters: "\r",
            hasCommand: false,
            hasControl: false,
            hasOption: true,
            highlighted: .none,
            calendarKeyboardEnabled: false,
            zoom: .month,
            isRightToLeft: false
        ) == .passToMenu)
    }

    @Test func scrollContainerRoutesVerticalArrowsAndReturnAndPreservesModifiersAndHorizontalKeys() {
        for (keyCode, chars, expected) in [
            (UInt16(125), nil as String?, MenuKeyRouting.Decision.stepScroll(1)),
            (UInt16(126), nil, .stepScroll(-1)),
            (UInt16(36), "\r", .openEvent),
            (UInt16(76), "\u{03}", .openEvent),
            (UInt16(49), " ", .passToMenu),
            (UInt16(53), "\u{1b}", .passToMenu),
        ] {
            #expect(MenuKeyRouting.decide(
                keyCode: keyCode,
                characters: chars,
                hasCommand: false,
                hasControl: false,
                hasOption: false,
                highlighted: .scrollContainer,
                calendarKeyboardEnabled: false,
                zoom: .month,
                isRightToLeft: false
            ) == expected)
        }

        // Modifiers prevent custom scroll/open actions.
        #expect(MenuKeyRouting.decide(
            keyCode: 125, characters: nil, hasCommand: true, hasControl: false, hasOption: false,
            highlighted: .scrollContainer, calendarKeyboardEnabled: true, zoom: .month, isRightToLeft: false
        ) == .passToMenu)
        #expect(MenuKeyRouting.decide(
            keyCode: 36, characters: "\r", hasCommand: false, hasControl: false, hasOption: true,
            highlighted: .scrollContainer, calendarKeyboardEnabled: true, zoom: .month, isRightToLeft: false
        ) == .passToMenu)

        // Left/right/"t" still route to the calendar when calendar keyboard navigation is enabled.
        #expect(MenuKeyRouting.decide(
            keyCode: 123, characters: nil, hasCommand: false, hasControl: false, hasOption: false,
            highlighted: .scrollContainer, calendarKeyboardEnabled: true, zoom: .month, isRightToLeft: false
        ) == .sendToCalendar(.leftArrow))
        #expect(MenuKeyRouting.decide(
            keyCode: 124, characters: nil, hasCommand: false, hasControl: false, hasOption: false,
            highlighted: .scrollContainer, calendarKeyboardEnabled: true, zoom: .month, isRightToLeft: false
        ) == .sendToCalendar(.rightArrow))
        #expect(MenuKeyRouting.decide(
            keyCode: 17, characters: "t", hasCommand: false, hasControl: false, hasOption: false,
            highlighted: .scrollContainer, calendarKeyboardEnabled: true, zoom: .month, isRightToLeft: false
        ) == .sendToCalendar(.character("t")))
    }
}
