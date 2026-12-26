import Foundation
import SwiftData
import Testing
@testable import Atlas

@MainActor
@Suite("Trip selection")
struct TripSelectionTests {
    let today = Fixture.day("2027-06-15")

    @Test func noTripsGivesEmptyState() {
        let selection = TripSelector.select(from: [], manualID: nil, today: today)
        #expect(selection.trip == nil)
        #expect(selection.lifecycle == nil)
    }

    @Test func activeTripWinsOverUpcoming() throws {
        let context = ModelContext(try Fixture.container())
        let upcoming = Fixture.trip("Upcoming", "2027-06-20", "2027-06-25", in: context)
        let active = Fixture.trip("Active", "2027-06-10", "2027-06-18", in: context)
        let selection = TripSelector.select(from: [upcoming, active], manualID: nil, today: today)
        #expect(selection.trip === active)
        #expect(selection.lifecycle == .active)
        #expect(!selection.isManual)
    }

    @Test func overlappingActiveTripsAreDeterministic() throws {
        let context = ModelContext(try Fixture.container())
        let b = Fixture.trip("Beta", "2027-06-12", "2027-06-20", in: context)
        let a = Fixture.trip("Alpha", "2027-06-12", "2027-06-16", in: context)
        let later = Fixture.trip("Later start", "2027-06-14", "2027-06-16", in: context)
        // Same start: name breaks the tie, regardless of input order.
        for order in [[b, a, later], [later, a, b], [a, later, b]] {
            let selection = TripSelector.select(from: order, manualID: nil, today: today)
            #expect(selection.trip === a)
            #expect(selection.activeTrips.count == 3)
        }
    }

    @Test func nearestUpcomingTripWhenNothingActive() throws {
        let context = ModelContext(try Fixture.container())
        let far = Fixture.trip("Far", "2027-09-01", "2027-09-05", in: context)
        let near = Fixture.trip("Near", "2027-07-01", "2027-07-05", in: context)
        let past = Fixture.trip("Past", "2027-01-01", "2027-01-05", in: context)
        let selection = TripSelector.select(from: [far, past, near], manualID: nil, today: today)
        #expect(selection.trip === near)
        #expect(selection.lifecycle == .upcoming)
    }

    @Test func onlyPastTripsGivesEmptyState() throws {
        let context = ModelContext(try Fixture.container())
        let past = Fixture.trip("Past", "2027-01-01", "2027-01-05", in: context)
        #expect(TripSelector.select(from: [past], manualID: nil, today: today).trip == nil)
    }

    @Test func manualSelectionWins() throws {
        let context = ModelContext(try Fixture.container())
        let active = Fixture.trip("Active", "2027-06-10", "2027-06-18", in: context)
        let past = Fixture.trip("Past", "2027-01-01", "2027-01-05", in: context)
        let selection = TripSelector.select(from: [active, past], manualID: past.id, today: today)
        #expect(selection.trip === past)
        #expect(selection.isManual)
        #expect(selection.lifecycle == .past)
    }

    @Test func staleManualSelectionFallsBack() throws {
        let context = ModelContext(try Fixture.container())
        let active = Fixture.trip("Active", "2027-06-10", "2027-06-18", in: context)
        let selection = TripSelector.select(from: [active], manualID: UUID(), today: today)
        #expect(selection.trip === active)
        #expect(!selection.isManual)
    }

    @Test func friendTripsAreNeverSelected() throws {
        let context = ModelContext(try Fixture.container())
        let friend = FriendProfile(name: "Test Friend", handle: "@t", homeCity: "X", colorIndex: 0)
        context.insert(friend)
        let theirs = Fixture.trip("Theirs", "2027-06-10", "2027-06-18", in: context)
        theirs.owner = friend
        #expect(TripSelector.select(from: [theirs], manualID: nil, today: today).trip == nil)
    }

    @Test func lifecycleBoundariesAreInclusive() throws {
        let context = ModelContext(try Fixture.container())
        let trip = Fixture.trip("T", "2027-06-15", "2027-06-15", in: context)
        #expect(trip.lifecycle(today: Fixture.day("2027-06-14")) == .upcoming)
        #expect(trip.lifecycle(today: Fixture.day("2027-06-15")) == .active)
        #expect(trip.lifecycle(today: Fixture.day("2027-06-16")) == .past)
        #expect(trip.dayNumber(today: Fixture.day("2027-06-15")) == 1)
    }
}

@MainActor
@Suite("Validation and Create Trip")
struct ValidationTests {
    let today = Fixture.day("2027-06-15")

    @Test func tripDates() {
        #expect(Validation.tripDates(start: today, end: today) == nil)
        #expect(Validation.tripDates(start: today, end: today.adding(days: 3)) == nil)
        #expect(Validation.tripDates(start: today, end: today.adding(days: -1)) != nil)
    }

    @Test func stayNeedsAtLeastOneNight() {
        #expect(Validation.stayDates(checkIn: today, checkOut: today) != nil)
        #expect(Validation.stayDates(checkIn: today, checkOut: today.adding(days: 1)) == nil)
    }

    @Test func journeyArrivalAfterDeparture() {
        let d = Date(timeIntervalSince1970: 1_000_000)
        #expect(Validation.journeyTimes(departure: d, arrival: d) != nil)
        #expect(Validation.journeyTimes(departure: d, arrival: d.addingTimeInterval(60)) == nil)
        #expect(Validation.journeyTimes(departure: d, arrival: nil) == nil)
    }

    @Test func tripName() {
        #expect(Validation.tripName("   ") != nil)
        #expect(Validation.tripName("Japan") == nil)
    }

    private func dest(_ name: String, _ country: String, _ cc: String, id: String) -> TripDestination {
        TripDestination(name: name, country: country, countryCode: cc, latitude: 0, longitude: 0, providerID: id)
    }

    @Test func draftRequiresDestinationAndValidDates() {
        let draft = TripDraft(today: today)
        #expect(!draft.isValid)
        #expect(draft.makeTrip() == nil)
        draft.add(dest("Tokyo", "Japan", "JP", id: "city-tokyo"))
        #expect(draft.isValid)
        draft.end = draft.start.adding(days: -1)
        #expect(draft.dateError != nil)
        #expect(draft.makeTrip() == nil)
    }

    @Test func draftNameIsSuggestedUntilEdited() {
        let draft = TripDraft(today: today)
        draft.add(dest("Tokyo", "Japan", "JP", id: "city-tokyo"))
        #expect(draft.resolvedName == "Tokyo Trip")
        draft.add(dest("Kyoto", "Japan", "JP", id: "city-kyoto"))
        #expect(draft.resolvedName == "Japan Trip")
        draft.add(dest("Kyoto", "Japan", "JP", id: "city-kyoto"))
        #expect(draft.destinations.count == 2, "Duplicate destinations are ignored")
        draft.nameBinding.wrappedValue = "Spring in Japan"
        draft.add(dest("Paris", "France", "FR", id: "city-paris"))
        #expect(draft.resolvedName == "Spring in Japan")
    }

    @Test func draftCreatesPersistableTrip() throws {
        let context = ModelContext(try Fixture.container())
        let draft = TripDraft(today: today)
        draft.add(dest("Lisbon", "Portugal", "PT", id: "city-lisbon"))
        draft.purpose = .business
        let trip = try #require(draft.makeTrip())
        context.insert(trip)
        try context.save()
        let fetched = try context.fetch(FetchDescriptor<Trip>())
        #expect(fetched.count == 1)
        #expect(fetched.first?.name == "Lisbon Trip")
        #expect(fetched.first?.purpose == .business)
        #expect(fetched.first?.destinations.first?.countryCode == "PT")
        #expect(fetched.first?.startDay == today.adding(days: 14))
        #expect(fetched.first?.hasItinerary == false, "A new trip starts empty")
    }
}

@MainActor
@Suite("Dates and time zones")
struct TimeZoneTests {
    @Test func dayKeyRoundTripsAndArithmetic() {
        let d = Fixture.day("2027-02-28")
        #expect(d.adding(days: 1).string == "2027-03-01")
        #expect(Fixture.day("2028-02-28").adding(days: 1).string == "2028-02-29")
        #expect(d.days(to: Fixture.day("2027-03-05")) == 5)
        #expect(DayKey("2027-13-01") == nil)
        #expect(DayKey.range(Fixture.day("2027-06-01"), Fixture.day("2027-06-03")).count == 3)
    }

    @Test func dayKeyIsIndependentOfDeviceTimeZone() {
        // 23:30 UTC on 1 June is already 2 June in Tokyo and still 1 June in Houston.
        let instant = Fixture.day("2027-06-01").date(hour: 23, minute: 30, in: Fixture.tz("UTC"))
        #expect(DayKey(instant, timeZone: Fixture.tz("Asia/Tokyo")).string == "2027-06-02")
        #expect(DayKey(instant, timeZone: Fixture.tz("America/Chicago")).string == "2027-06-01")
    }

    @Test func overnightTransPacificFlight() throws {
        let context = ModelContext(try Fixture.container())
        let trip = Fixture.trip("Japan", "2027-06-01", "2027-06-10", in: context)
        let iah = Fixture.place("IAH", kind: .airport, city: "Houston", cc: "US", tz: "America/Chicago", code: "IAH", in: context)
        let nrt = Fixture.place("NRT", kind: .airport, city: "Tokyo", cc: "JP", tz: "Asia/Tokyo", code: "NRT", in: context)
        // Departs 10:50 CDT, arrives 14:25 JST the next day.
        let j = Fixture.journey(trip, .flight, from: iah, to: nrt, depart: ("2027-06-01", 10, 50),
                                arrive: ("2027-06-02", 14, 25), in: context)
        #expect(j.departureDay.string == "2027-06-01")
        #expect(j.arrivalDay?.string == "2027-06-02")
        #expect(j.arrivalDayOffset == 1)
        #expect(j.duration == TimeInterval(13 * 3600 + 35 * 60))
        #expect(Format.time(j.departureTime!, in: j.departureTimeZone).contains("10:50") ||
                Format.time(j.departureTime!, in: j.departureTimeZone).contains("10.50"))
    }

    @Test func eastboundDateLineArrivesTheDayBefore() throws {
        let context = ModelContext(try Fixture.container())
        let trip = Fixture.trip("Return", "2027-06-01", "2027-06-10", in: context)
        let hnd = Fixture.place("HND", kind: .airport, city: "Tokyo", cc: "JP", tz: "Asia/Tokyo", in: context)
        let iah = Fixture.place("IAH", kind: .airport, city: "Houston", cc: "US", tz: "America/Chicago", in: context)
        // Departs 09:00 JST on 10 June and lands 07:00 CDT the same calendar day, 12 h later.
        let j = Fixture.journey(trip, .flight, from: hnd, to: iah, depart: ("2027-06-10", 9, 0),
                                arrive: ("2027-06-10", 7, 0), in: context)
        #expect(j.arrivalDayOffset == 0)
        #expect(j.duration == TimeInterval(12 * 3600))
        let late = Fixture.journey(trip, .flight, from: hnd, to: iah, depart: ("2027-06-10", 1, 0),
                                   arrive: ("2027-06-09", 20, 0), in: context)
        #expect(late.arrivalDayOffset == -1)
    }

    @Test func passingTimeDoesNotCompleteAJourney() throws {
        let context = ModelContext(try Fixture.container())
        let trip = Fixture.trip("Old", "2020-01-01", "2020-01-03", in: context)
        let a = Fixture.place("A", city: "A", cc: "US", tz: "UTC", in: context)
        let b = Fixture.place("B", city: "B", cc: "US", tz: "UTC", in: context)
        let j = Fixture.journey(trip, .train, from: a, to: b, depart: ("2020-01-01", 9, 0),
                                arrive: ("2020-01-01", 11, 0), status: .booked, in: context)
        #expect(j.status == .booked)
        #expect(!j.isConfirmed)
    }

    @Test func untimedEventsSortAfterTimedOnesSameDay() throws {
        let context = ModelContext(try Fixture.container())
        let trip = Fixture.trip("T", "2027-06-01", "2027-06-03", in: context)
        let city = Fixture.place("Museum", kind: .attraction, city: "Rome", cc: "IT", tz: "Europe/Rome", in: context)
        let untimed = Visit(place: city, day: Fixture.day("2027-06-02"))
        let timed = Visit(place: city, day: Fixture.day("2027-06-02"),
                          time: Fixture.day("2027-06-02").date(hour: 18, minute: 0, in: Fixture.tz("Europe/Rome")))
        for v in [untimed, timed] { context.insert(v); v.trip = trip }
        let entries = ItineraryBuilder.entries(for: trip).filter { $0.day == Fixture.day("2027-06-02") }
        #expect(entries.map(\.ref) == [.visit(timed.id), .visit(untimed.id)])
    }
}

@MainActor
@Suite("Itinerary")
struct ItineraryTests {
    @Test func stayProducesCheckInAndCheckOutFromOneRecord() throws {
        let context = ModelContext(try Fixture.container())
        let trip = Fixture.trip("T", "2027-06-01", "2027-06-05", in: context)
        let hotel = Fixture.place("Hotel", kind: .accommodation, city: "Kyoto", cc: "JP", tz: "Asia/Tokyo", in: context)
        let stay = Stay(place: hotel, category: .ryokan, checkIn: Fixture.day("2027-06-02"), checkOut: Fixture.day("2027-06-04"))
        context.insert(stay)
        stay.trip = trip
        let entries = ItineraryBuilder.entries(for: trip)
        #expect(entries.count == 2)
        #expect(entries.allSatisfy { $0.ref == .stay(stay.id) })
        #expect(entries.map(\.kind) == [.checkIn, .checkOut])
        #expect(stay.nights == 2)
        #expect(ItineraryBuilder.counts(for: trip).first { $0.0 == .stay }?.1 == 1, "One stay, not two rows")
    }

    @Test func buildIncludesEmptyDaysAndTitles() throws {
        let context = ModelContext(try Fixture.container())
        let trip = Fixture.trip("T", "2027-06-01", "2027-06-04", in: context)
        let hotel = Fixture.place("Hotel", kind: .accommodation, city: "Kyoto", cc: "JP", tz: "Asia/Tokyo", in: context)
        let stay = Stay(place: hotel, category: .hotel, checkIn: Fixture.day("2027-06-01"), checkOut: Fixture.day("2027-06-03"))
        context.insert(stay)
        stay.trip = trip
        let days = ItineraryBuilder.build(trip: trip, today: Fixture.day("2027-06-02"))
        #expect(days.map(\.day.string) == ["2027-06-01", "2027-06-02", "2027-06-03", "2027-06-04"])
        #expect(days[0].title == "Kyoto")
        #expect(days[1].isToday)
        #expect(days[3].entries.isEmpty)
        #expect(days.map(\.dayNumber) == [1, 2, 3, 4])
    }

    @Test func filterHidesRowsButNotData() throws {
        let context = ModelContext(try Fixture.container())
        let trip = Fixture.trip("T", "2027-06-01", "2027-06-02", in: context)
        let r = Fixture.place("Ramen", kind: .restaurant, city: "Tokyo", cc: "JP", tz: "Asia/Tokyo", in: context)
        let m = Fixture.place("Museum", kind: .attraction, city: "Tokyo", cc: "JP", tz: "Asia/Tokyo", in: context)
        let d = DiningVisit(place: r, day: Fixture.day("2027-06-01")); context.insert(d); d.trip = trip
        let v = Visit(place: m, day: Fixture.day("2027-06-01")); context.insert(v); v.trip = trip
        let dining = ItineraryBuilder.build(trip: trip, filter: .dining, today: Fixture.day("2027-06-01"))
        #expect(dining.count == 1)
        #expect(dining[0].entries.map(\.ref) == [.dining(d.id)])
        #expect(trip.visits.count == 1)
    }

    @Test func sharingPermissionsHideCategories() throws {
        let context = ModelContext(try Fixture.container())
        let trip = Fixture.trip("T", "2027-06-01", "2027-06-02", in: context)
        let r = Fixture.place("Ramen", kind: .restaurant, city: "Tokyo", cc: "JP", tz: "Asia/Tokyo", in: context)
        let d = DiningVisit(place: r, day: Fixture.day("2027-06-01")); context.insert(d); d.trip = trip
        var permissions = SharingPermissions.all
        permissions.dining = false
        #expect(ItineraryBuilder.entries(for: trip, permissions: permissions).isEmpty)
        #expect(ItineraryBuilder.entries(for: trip, permissions: .all).count == 1)
    }
}

