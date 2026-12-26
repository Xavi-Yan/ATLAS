import Foundation

struct TripSelection {
    var trip: Trip?
    var lifecycle: TripLifecycle?
    var isManual: Bool
    /// All currently active trips (more than one means the UI offers a selector).
    var activeTrips: [Trip]
}

/// Decides which trip the Trip tab shows.
///
/// 1. A trip the user picked manually (if it still exists).
/// 2. The active trip; with several, the earliest start (then name, then id) wins.
/// 3. The nearest upcoming trip.
/// 4. Nothing (the UI shows an empty state; past trips remain selectable).
enum TripSelector {
    static func select(from trips: [Trip], manualID: UUID?, today: DayKey) -> TripSelection {
        let mine = trips.filter(\.isMine)
        let active = mine
            .filter { $0.lifecycle(today: today) == .active }
            .sorted(by: deterministicOrder)

        if let manualID, let manual = mine.first(where: { $0.id == manualID }) {
            return TripSelection(trip: manual, lifecycle: manual.lifecycle(today: today), isManual: true, activeTrips: active)
        }
        if let first = active.first {
            return TripSelection(trip: first, lifecycle: .active, isManual: false, activeTrips: active)
        }
        let upcoming = mine
            .filter { $0.lifecycle(today: today) == .upcoming }
            .sorted(by: deterministicOrder)
        if let next = upcoming.first {
            return TripSelection(trip: next, lifecycle: .upcoming, isManual: false, activeTrips: [])
        }
        return TripSelection(trip: nil, lifecycle: nil, isManual: false, activeTrips: [])
    }

    static func deterministicOrder(_ a: Trip, _ b: Trip) -> Bool {
        if a.startDay != b.startDay { return a.startDay < b.startDay }
        if a.name != b.name { return a.name.localizedStandardCompare(b.name) == .orderedAscending }
        return a.id.uuidString < b.id.uuidString
    }

    /// Trips grouped for the trip picker.
    static func grouped(_ trips: [Trip], today: DayKey) -> (active: [Trip], upcoming: [Trip], past: [Trip]) {
        let mine = trips.filter(\.isMine)
        return (
            mine.filter { $0.lifecycle(today: today) == .active }.sorted(by: deterministicOrder),
            mine.filter { $0.lifecycle(today: today) == .upcoming }.sorted(by: deterministicOrder),
            mine.filter { $0.lifecycle(today: today) == .past }.sorted { $0.endDay > $1.endDay }
        )
    }
}

enum Validation {
    static func tripDates(start: DayKey, end: DayKey) -> String? {
        end < start ? "The trip must end on or after its start date." : nil
    }

    static func tripName(_ name: String) -> String? {
        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Give your trip a name." : nil
    }

    static func stayDates(checkIn: DayKey, checkOut: DayKey) -> String? {
        checkOut <= checkIn ? "Check-out must be at least one night after check-in." : nil
    }

    static func journeyTimes(departure: Date?, arrival: Date?) -> String? {
        guard let departure, let arrival else { return nil }
        return arrival <= departure ? "Arrival must be after departure." : nil
    }

    static func endpoints(origin: Place?, destination: Place?, mode: TravelMode) -> String? {
        if origin == nil || destination == nil { return "Choose both \(mode.originLabel.lowercased()) and \(mode.destinationLabel.lowercased())." }
        if let o = origin, let d = destination, o.id == d.id, mode != .drive { return "Origin and destination must differ." }
        return nil
    }
}
