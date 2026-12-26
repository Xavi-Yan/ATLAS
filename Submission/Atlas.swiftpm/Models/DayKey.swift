import Foundation

/// A calendar date with no time and no time zone (e.g. "2027-06-11").
///
/// Atlas stores date-only facts (trip ranges, untimed visits, check-in days) as `DayKey`
/// strings instead of manufacturing an arbitrary midnight timestamp. Exact moments are
/// stored separately as absolute `Date`s plus an IANA time-zone identifier.
nonisolated struct DayKey: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Parses `yyyy-MM-dd`.
    init?(_ string: String) {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    /// The calendar date of `date` as observed in `timeZone`.
    init(_ date: Date, timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    static func today(in timeZone: TimeZone = .current, now: Date = .now) -> DayKey {
        DayKey(now, timeZone: timeZone)
    }

    var string: String { String(format: "%04d-%02d-%02d", year, month, day) }
    var description: String { string }

    private static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// Noon UTC on this date; a stable anchor for arithmetic and date-only formatting.
    var anchorDate: Date {
        DayKey.utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast
    }

    /// Midnight at the start of this date in `timeZone`.
    func startDate(in timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? anchorDate
    }

    /// A moment on this date at the given local wall-clock time in `timeZone`.
    func date(hour: Int, minute: Int, in timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? anchorDate
    }

    func adding(days: Int) -> DayKey {
        let d = DayKey.utc.date(byAdding: .day, value: days, to: anchorDate) ?? anchorDate
        return DayKey(d, timeZone: TimeZone(identifier: "UTC")!)
    }

    /// Whole days from `self` to `other` (positive when `other` is later).
    func days(to other: DayKey) -> Int {
        DayKey.utc.dateComponents([.day], from: anchorDate, to: other.anchorDate).day ?? 0
    }

    static func < (lhs: DayKey, rhs: DayKey) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    /// Inclusive range of days.
    static func range(_ start: DayKey, _ end: DayKey) -> [DayKey] {
        guard start <= end else { return [start] }
        return (0...start.days(to: end)).map { start.adding(days: $0) }
    }

    // MARK: Formatting (date-only values are formatted in UTC against the noon anchor)

    private func formatted(_ style: Date.FormatStyle) -> String {
        var s = style
        s.timeZone = TimeZone(identifier: "UTC")!
        return anchorDate.formatted(s)
    }

    /// "Jun 11"
    var shortText: String { formatted(.dateTime.month(.abbreviated).day()) }
    /// "June 11"
    var longText: String { formatted(.dateTime.month(.wide).day()) }
    /// "Thu, Jun 11"
    var weekdayText: String { formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
    /// "Thu, Jun 11, 2027"
    var fullText: String { formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()) }
    /// "Jun 11, 2027"
    var mediumText: String { formatted(.dateTime.month(.abbreviated).day().year()) }
}

nonisolated extension DayKey {
    /// "Jun 10 – 19, 2027" style range text.
    static func rangeText(_ start: DayKey, _ end: DayKey) -> String {
        if start == end { return start.mediumText }
        if start.year == end.year {
            if start.month == end.month {
                return "\(start.shortText) – \(end.day), \(end.year)"
            }
            return "\(start.shortText) – \(end.shortText), \(end.year)"
        }
        return "\(start.mediumText) – \(end.mediumText)"
    }
}
