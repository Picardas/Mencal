import Foundation
import Testing
@testable import Mencal

@Suite struct PreferencesTests {
    @Test func registeredDefaultsEnableAndDisableCleanlyFromFreshSuite() {
        withTestDefaults { defaults in
            let priorRegistration = defaults.volatileDomain(forName: UserDefaults.registrationDomain)
            defer { defaults.setVolatileDomain(priorRegistration, forName: UserDefaults.registrationDomain) }

            let expectedBools: [(String, Bool)] = [
                (PrefKey.showDay, PrefDefault.showDay),
                (PrefKey.showYear, PrefDefault.showYear),
                (PrefKey.useCustomFormat, PrefDefault.useCustomFormat),
                (PrefKey.showWeekNumbers, PrefDefault.showWeekNumbers),
                (PrefKey.dimWeekends, PrefDefault.dimWeekends),
                (PrefKey.showAllDayEvents, PrefDefault.showAllDayEvents),
                (PrefKey.calendarKeyboardNavigation, PrefDefault.calendarKeyboardNavigation),
                (PrefKey.upcomingExpanded, PrefDefault.upcomingExpanded),
                (PrefKey.disableGlassCorner, PrefDefault.disableGlassCorner),
                (PrefKey.disableGrayHighlight, PrefDefault.disableGrayHighlight),
                (PrefKey.disableCornerAlignment, PrefDefault.disableCornerAlignment),
            ]
            let expectedStrings: [(String, String)] = [
                (PrefKey.displayMode, PrefDefault.displayMode.rawValue),
                (PrefKey.weekdayStyle, PrefDefault.weekdayStyle.rawValue),
                (PrefKey.monthStyle, PrefDefault.monthStyle.rawValue),
                (PrefKey.customFormat, PrefDefault.customFormat),
                (PrefKey.agendaRange, PrefDefault.agendaRange.rawValue),
                (PrefKey.calendarApp, PrefDefault.calendarApp),
            ]

            for (key, _) in expectedBools {
                #expect(defaults.object(forKey: key) == nil)
            }
            for (key, _) in expectedStrings {
                #expect(defaults.object(forKey: key) == nil)
            }
            #expect(defaults.object(forKey: PrefKey.firstWeekday) == nil)

            defaults.register(defaults: PrefDefault.registration)

            for (key, defaultValue) in expectedBools {
                #expect(defaults.bool(forKey: key) == defaultValue)
                defaults.set(!defaultValue, forKey: key)
                #expect(defaults.bool(forKey: key) == !defaultValue)
                defaults.removeObject(forKey: key)
                #expect(defaults.bool(forKey: key) == defaultValue)
            }

            for (key, defaultValue) in expectedStrings {
                #expect(defaults.string(forKey: key) == defaultValue)
                defaults.set("custom-override", forKey: key)
                #expect(defaults.string(forKey: key) == "custom-override")
                defaults.removeObject(forKey: key)
                #expect(defaults.string(forKey: key) == defaultValue)
            }

            #expect(defaults.integer(forKey: PrefKey.firstWeekday) == PrefDefault.firstWeekday)
            defaults.set(2, forKey: PrefKey.firstWeekday)
            #expect(defaults.integer(forKey: PrefKey.firstWeekday) == 2)
            defaults.removeObject(forKey: PrefKey.firstWeekday)
            #expect(defaults.integer(forKey: PrefKey.firstWeekday) == PrefDefault.firstWeekday)
        }
    }

    @Test func calendarMencalFirstWeekdayOverridesAndRestoresRegionDefault() {
        var usBase = gregorian("America/New_York", firstWeekday: 1)
        usBase.minimumDaysInFirstWeek = 1

        var ukBase = gregorian("Europe/London", firstWeekday: 2)
        ukBase.minimumDaysInFirstWeek = 4

        for weekday in 1...7 {
            let usOverridden = Calendar.mencal(firstWeekday: weekday, base: usBase)
            #expect(usOverridden.firstWeekday == weekday)
            #expect(usOverridden.minimumDaysInFirstWeek == 1)
            #expect(usOverridden.timeZone == usBase.timeZone)

            let ukOverridden = Calendar.mencal(firstWeekday: weekday, base: ukBase)
            #expect(ukOverridden.firstWeekday == weekday)
            #expect(ukOverridden.minimumDaysInFirstWeek == 4)
            #expect(ukOverridden.timeZone == ukBase.timeZone)
        }

        for regionDefault in [PrefDefault.firstWeekday, -1, 8] {
            #expect(Calendar.mencal(firstWeekday: regionDefault, base: usBase).firstWeekday == 1)
            #expect(Calendar.mencal(firstWeekday: regionDefault, base: ukBase).firstWeekday == 2)
        }
    }
}
