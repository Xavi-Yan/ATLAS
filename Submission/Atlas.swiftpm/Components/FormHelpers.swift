import SwiftUI

/// Picks a calendar date without inventing a time or time zone.
struct DayKeyPicker: View {
    let title: String
    @Binding var day: DayKey
    var range: ClosedRange<DayKey>? = nil

    private static let utc = TimeZone(identifier: "UTC")!

    var body: some View {
        let binding = Binding<Date>(
            get: { day.anchorDate },
            set: { day = DayKey($0, timeZone: DayKeyPicker.utc) })
        Group {
            if let range {
                DatePicker(title, selection: binding, in: range.lowerBound.anchorDate...range.upperBound.anchorDate, displayedComponents: .date)
            } else {
                DatePicker(title, selection: binding, displayedComponents: .date)
            }
        }
        .environment(\.timeZone, DayKeyPicker.utc)
    }
}

/// An optional local wall-clock time for a date-only event.
struct OptionalTimeRow: View {
    let title: String
    @Binding var isOn: Bool
    @Binding var time: Date
    let timeZone: TimeZone

    var body: some View {
        Toggle(title, isOn: $isOn.animation())
        if isOn {
            DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                .environment(\.timeZone, timeZone)
        }
    }
}

nonisolated extension TimeMath {
    /// A reference date holding a wall-clock time in `timeZone` (for time-only pickers).
    static func clock(_ hour: Int, _ minute: Int, in timeZone: TimeZone) -> Date {
        DayKey.today(in: timeZone).date(hour: hour, minute: minute, in: timeZone)
    }

    static func hourMinute(of date: Date, in timeZone: TimeZone) -> (Int, Int) {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        let comps = c.dateComponents([.hour, .minute], from: date)
        return (comps.hour ?? 0, comps.minute ?? 0)
    }

    /// Combines a calendar date with the wall-clock time of `time`, both in `timeZone`.
    static func combine(_ day: DayKey, time: Date, in timeZone: TimeZone) -> Date {
        let (h, m) = hourMinute(of: time, in: timeZone)
        return day.date(hour: h, minute: m, in: timeZone)
    }
}

struct ValidationRow: View {
    let message: String?

    var body: some View {
        if let message {
            Section { Label(message, systemImage: "exclamationmark.circle").foregroundStyle(Palette.warning).font(.footnote) }
        }
    }
}

extension Trip {
    /// A sensible default day for a new item: the last used day, else today if the trip is
    /// active, else the first day.
    @MainActor func defaultDay(session: AddSession, today: DayKey = .today()) -> DayKey {
        if let last = session.lastDay, last >= startDay, last <= endDay { return last }
        if lifecycle(today: today) == .active { return today }
        return startDay
    }

    /// Coordinate hints for nearby search.
    var searchAnchor: GeoCoordinate? {
        stays.compactMap { $0.place?.coordinate }.first ?? destinations.first?.coordinate
    }
}
