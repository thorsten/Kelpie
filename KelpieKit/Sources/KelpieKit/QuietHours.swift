import Foundation

/// A span of the day, the same on every day: the Mac posts no notifications in its
/// own, the iPad keeps its screen dimmed in its own.
/// Both ends are minutes after midnight. A span whose start is later than its end
/// runs over midnight; one whose ends are equal covers nothing.
public struct QuietHours: Sendable, Equatable {
    public static let minutesPerDay = 24 * 60
    /// 22:00 to 7:00, what the Mac's settings show before anything is chosen.
    public static let standard = QuietHours(from: 22 * 60, until: 7 * 60)

    public let from: Int
    public let until: Int

    /// Values outside of a day are taken around the clock: 1500 is 1:00.
    public init(from: Int, until: Int) {
        func wrapped(_ minutes: Int) -> Int {
            ((minutes % Self.minutesPerDay) + Self.minutesPerDay) % Self.minutesPerDay
        }
        self.from = wrapped(from)
        self.until = wrapped(until)
    }

    /// Whether a minute of the day lies in the span. The start belongs to it, the end
    /// does not.
    public func contains(minuteOfDay minute: Int) -> Bool {
        if from == until { return false }
        if from < until { return minute >= from && minute < until }
        return minute >= from || minute < until
    }

    public func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        contains(minuteOfDay: Self.minuteOfDay(date, calendar: calendar))
    }

    public static func minuteOfDay(_ date: Date, calendar: Calendar = .current) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// A date on which the clock shows the given minute of the day, for a time picker.
    public static func date(minuteOfDay minute: Int, calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
        return calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: start) ?? start
    }
}
