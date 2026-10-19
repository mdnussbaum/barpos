import Foundation

/// A bar's day runs past midnight. Anything before `startHour` (default 5 AM) belongs to
/// the previous day — so a 1:30 AM sale on Saturday counts toward Friday night.
enum BusinessDay {
    /// Set by InventoryVM on launch and whenever the Admin setting changes.
    static var startHour: Int = 5

    /// The date (at midnight) of the business day `date` belongs to.
    static func day(for date: Date, calendar: Calendar = .current) -> Date {
        let shifted = calendar.date(byAdding: .hour, value: -startHour, to: date) ?? date
        return calendar.startOfDay(for: shifted)
    }

    /// When the business day labelled `day` begins (e.g. Oct 19 → Oct 19 at 5:00 AM).
    static func start(of day: Date, calendar: Calendar = .current) -> Date {
        let midnight = calendar.startOfDay(for: day)
        return calendar.date(byAdding: .hour, value: startHour, to: midnight) ?? midnight
    }

    /// When the business day labelled `day` ends (exclusive): the next morning at the start hour.
    static func end(of day: Date, calendar: Calendar = .current) -> Date {
        let midnight = calendar.startOfDay(for: day)
        let nextMidnight = calendar.date(byAdding: .day, value: 1, to: midnight) ?? midnight
        return calendar.date(byAdding: .hour, value: startHour, to: nextMidnight) ?? nextMidnight
    }
}
