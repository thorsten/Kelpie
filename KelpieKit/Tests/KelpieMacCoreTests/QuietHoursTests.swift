import Foundation
import KelpieMacCore
import Testing

struct QuietHoursTests {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    @Test func aSpanWithinOneDay() {
        let hours = QuietHours(from: 13 * 60, until: 14 * 60 + 30)
        #expect(!hours.contains(minuteOfDay: 12 * 60 + 59))
        #expect(hours.contains(minuteOfDay: 13 * 60))
        #expect(hours.contains(minuteOfDay: 14 * 60 + 29))
        #expect(!hours.contains(minuteOfDay: 14 * 60 + 30))
    }

    @Test func aSpanOverMidnight() {
        let hours = QuietHours.standard
        #expect(!hours.contains(minuteOfDay: 21 * 60 + 59))
        #expect(hours.contains(minuteOfDay: 22 * 60))
        #expect(hours.contains(minuteOfDay: 0))
        #expect(hours.contains(minuteOfDay: 6 * 60 + 59))
        #expect(!hours.contains(minuteOfDay: 7 * 60))
        #expect(!hours.contains(minuteOfDay: 12 * 60))
    }

    @Test func equalEndsCoverNothing() {
        let hours = QuietHours(from: 8 * 60, until: 8 * 60)
        #expect(!hours.contains(minuteOfDay: 8 * 60))
        #expect(!hours.contains(minuteOfDay: 0))
    }

    @Test func valuesOutsideOfADayAreTakenAroundTheClock() {
        #expect(QuietHours(from: 1500, until: -60) == QuietHours(from: 60, until: 23 * 60))
    }

    @Test func aDateIsReadInTheCalendarsTimeZone() {
        // 2026-11-30 23:15 UTC.
        let date = Date(timeIntervalSince1970: 1_796_080_500)
        #expect(QuietHours.minuteOfDay(date, calendar: utc) == 23 * 60 + 15)
        #expect(QuietHours.standard.contains(date, calendar: utc))
        var berlin = utc
        berlin.timeZone = TimeZone(identifier: "Europe/Berlin")!
        #expect(QuietHours.minuteOfDay(date, calendar: berlin) == 15)
    }

    @Test func aPickersDateGivesTheMinuteBack() {
        for minute in [0, 7 * 60, 22 * 60 + 45, 23 * 60 + 59] {
            #expect(QuietHours.minuteOfDay(QuietHours.date(minuteOfDay: minute, calendar: utc), calendar: utc) == minute)
        }
    }
}
