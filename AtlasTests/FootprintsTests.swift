import Foundation
import SwiftData
import Testing
@testable import Atlas

@MainActor
@Suite("Footprints statistics")
struct FootprintsTests {
    let today = Fixture.day("2027-12-01")

    @Test func emptyDataGivesZeroes() {
        let stats = FootprintsCalculator.compute(trips: [], today: today)
        #expect(stats.countryCount == 0)
        #expect(stats.journeyCount == 0)
        #expect(stats.diningCount == 0)
        #expect(stats.totalDistanceKm == 0)
    }

    @Test func restaurantVisitsCountVisitsAndUniqueRestaurantsSeparately() throws {
        let context = ModelContext(try Fixture.container())
        let t1 = Fixture.trip("One", "2027-03-01", "2027-03-05", in: context)
        let t2 = Fixture.trip("Two", "2027-09-01", "2027-09-05", in: context)
        let sushi = Fixture.place("Sushi Dai", kind: .restaurant, city: "Tokyo", cc: "JP", tz: "Asia/Tokyo", cuisine: "Sushi", in: context)
        let ramen = Fixture.place("Ramen", kind: .restaurant, city: "Tokyo", cc: "JP", tz: "Asia/Tokyo", cuisine: "Ramen", in: context)
        let osaka = Fixture.place("Okonomiyaki", kind: .restaurant, city: "Osaka", cc: "JP", tz: "Asia/Tokyo", cuisine: "Okonomiyaki", in: context)
        func dine(_ trip: Trip, _ p: Place, _ day: String, _ status: VisitStatus, rating: Int? = nil) {
            let d = DiningVisit(place: p, day: Fixture.day(day), status: status)
            d.rating = rating
            context.insert(d); d.trip = trip
        }
        dine(t1, sushi, "2027-03-02", .visited, rating: 5)
        dine(t2, sushi, "2027-09-02", .visited, rating: 4)       // same restaurant, second visit
        dine(t1, ramen, "2027-03-03", .visited)
        dine(t2, osaka, "2027-09-03", .planned)                  // planned: never counts
        dine(t2, ramen, "2027-09-04", .skipped)                  // skipped: never counts

        let stats = FootprintsCalculator.compute(trips: [t1, t2], today: today)
        #expect(stats.diningCount == 3)
        #expect(stats.uniqueRestaurants == 2)
        #expect(stats.diningCities == 1)
        #expect(stats.diningCountries == 1)
        #expect(stats.favoriteRestaurants.map(\.title) == ["Sushi Dai"])
        #expect(stats.cuisines.first?.title == "Sushi")
        #expect(stats.cuisines.first?.count == 2)
    }

    @Test func onlyCompletedJourneysCount() throws {
        let context = ModelContext(try Fixture.container())
        let trip = Fixture.trip("T", "2027-05-01", "2027-05-10", in: context)
        let a = Fixture.place("A", kind: .station, city: "Paris", cc: "FR", tz: "Europe/Paris", lat: 48.88, lon: 2.35, in: context)
        let b = Fixture.place("B", kind: .station, city: "London", cc: "GB", tz: "Europe/London", lat: 51.53, lon: -0.12, in: context)
        Fixture.journey(trip, .train, from: a, to: b, depart: ("2027-05-01", 9, 0), arrive: ("2027-05-01", 10, 30), status: .completed, in: context)
        Fixture.journey(trip, .train, from: b, to: a, depart: ("2027-05-05", 9, 0), arrive: ("2027-05-05", 12, 30), status: .booked, in: context)
        Fixture.journey(trip, .train, from: b, to: a, depart: ("2027-05-06", 9, 0), arrive: ("2027-05-06", 12, 30), status: .cancelled, in: context)
        let stats = FootprintsCalculator.compute(trips: [trip], today: today)
        #expect(stats.journeyCount == 1)
        #expect(stats.journeysByMode[.train] == 1)
        #expect(stats.timeInTransit == 2.5 * 3600)
        #expect(stats.totalDistanceKm > 300 && stats.totalDistanceKm < 400)
    }

    @Test func connectionsAreNotVisitsAndReturnHomeIsIgnored() throws {
        let context = ModelContext(try Fixture.container())
        let trip = Fixture.trip("Greece", "2027-06-01", "2027-06-10", in: context)
        let iah = Fixture.place("IAH", kind: .airport, city: "Houston", cc: "US", tz: "America/Chicago", code: "IAH", in: context)
        let fra = Fixture.place("FRA", kind: .airport, city: "Frankfurt", cc: "DE", tz: "Europe/Berlin", code: "FRA", in: context)
        let ath = Fixture.place("ATH", kind: .airport, city: "Athens", cc: "GR", tz: "Europe/Athens", code: "ATH", in: context)
        let hotel = Fixture.place("Hotel", kind: .accommodation, city: "Athens", cc: "GR", tz: "Europe/Athens", in: context)
        Fixture.journey(trip, .flight, from: iah, to: fra, depart: ("2027-06-01", 16, 0), arrive: ("2027-06-02", 8, 30), in: context)
        Fixture.journey(trip, .flight, from: fra, to: ath, depart: ("2027-06-02", 10, 15), arrive: ("2027-06-02", 14, 0), in: context)
        Fixture.journey(trip, .flight, from: ath, to: iah, depart: ("2027-06-10", 11, 0), arrive: ("2027-06-10", 19, 0), in: context)
        let stay = Stay(place: hotel, category: .hotel, checkIn: Fixture.day("2027-06-02"), checkOut: Fixture.day("2027-06-10"))
        stay.bookingStatus = .completed
        context.insert(stay); stay.trip = trip

        let stats = FootprintsCalculator.compute(trips: [trip], today: today)
        #expect(stats.visitedCountryCodes == ["GR"], "Frankfurt is a connection and Houston is home")
        #expect(stats.cities.map(\.title) == ["Athens"])
        #expect(stats.transitStops.map(\.title) == ["Frankfurt"])
        #expect(stats.journeyCount == 3)
        #expect(stats.topAirports.first { $0.title == "ATH" }?.count == 2)
        #expect(stats.stayCount == 1)
        #expect(stats.totalNights == 8)
    }

    @Test func aLongLayoverWithAVisitIsAVisit() throws {
        let context = ModelContext(try Fixture.container())
        let trip = Fixture.trip("T", "2027-06-01", "2027-06-10", in: context)
        let iah = Fixture.place("IAH", kind: .airport, city: "Houston", cc: "US", tz: "America/Chicago", in: context)
        let fra = Fixture.place("FRA", kind: .airport, city: "Frankfurt", cc: "DE", tz: "Europe/Berlin", in: context)
        let ath = Fixture.place("ATH", kind: .airport, city: "Athens", cc: "GR", tz: "Europe/Athens", in: context)
        let museum = Fixture.place("Städel", kind: .attraction, city: "Frankfurt", cc: "DE", tz: "Europe/Berlin", in: context)
        Fixture.journey(trip, .flight, from: iah, to: fra, depart: ("2027-06-01", 16, 0), arrive: ("2027-06-02", 8, 30), in: context)
        Fixture.journey(trip, .flight, from: fra, to: ath, depart: ("2027-06-02", 20, 0), arrive: ("2027-06-02", 23, 30), in: context)
        let v = Visit(place: museum, day: Fixture.day("2027-06-02"), status: .visited)
        context.insert(v); v.trip = trip
        let stats = FootprintsCalculator.compute(trips: [trip], today: today)
        #expect(stats.visitedCountryCodes.contains("DE"))
        #expect(stats.transitStops.isEmpty)
    }

    @Test func placesAreDeduplicatedAndNotDoubleCountedAcrossCategories() throws {
        let context = ModelContext(try Fixture.container())
        let t1 = Fixture.trip("A", "2026-04-01", "2026-04-03", in: context)
        let t2 = Fixture.trip("B", "2027-04-01", "2027-04-03", in: context)
        let tower = Fixture.place("Eiffel Tower", kind: .attraction, city: "Paris", cc: "FR", tz: "Europe/Paris", in: context)
        for t in [t1, t2] {
            let v = Visit(place: tower, day: t.startDay, status: .visited)
            context.insert(v); v.trip = t
        }
        let all = FootprintsCalculator.compute(trips: [t1, t2], today: today)
        #expect(all.visitCount == 2)
        #expect(all.uniquePlaces == 1)
        #expect(all.cityCount == 1)
        #expect(all.countryCount == 1)
        #expect(all.availableYears == [2027, 2026])

        let only2026 = FootprintsCalculator.compute(trips: [t1, t2], year: 2026, today: today)
        #expect(only2026.visitCount == 1)
        #expect(only2026.completedTrips.map(\.name) == ["A"])
    }

    @Test func friendTripsRespectSharingPermissions() throws {
        let context = ModelContext(try Fixture.container())
        let friend = FriendProfile(name: "F", handle: "@f", homeCity: "X", colorIndex: 0)
        context.insert(friend)
        let trip = Fixture.trip("Theirs", "2027-04-01", "2027-04-03", in: context)
        trip.owner = friend
        var permissions = SharingPermissions.all
        permissions.dining = false
        trip.sharedPermissions = permissions
        let r = Fixture.place("R", kind: .restaurant, city: "Lisbon", cc: "PT", tz: "Europe/Lisbon", in: context)
        let d = DiningVisit(place: r, day: trip.startDay, status: .visited); context.insert(d); d.trip = trip
        #expect(FootprintsCalculator.compute(trips: [trip], today: today).diningCount == 0)
    }

    @Test func sampleDataStatisticsAreConsistent() throws {
        let context = ModelContext(try Fixture.container())
        let defaults = UserDefaults(suiteName: "atlas.tests.footprints.\(UUID().uuidString)")!
        SampleDataSeeder.seedIfNeeded(context: context, today: today, defaults: defaults)
        let mine = try context.fetch(FetchDescriptor<Trip>()).filter(\.isMine)
        let stats = FootprintsCalculator.compute(trips: mine, today: today)
        #expect(stats.countryCount >= 4)
        #expect(stats.diningCount >= 2)
        #expect(stats.uniqueRestaurants <= stats.diningCount)
        #expect(stats.uniquePlaces <= stats.visitCount)
        #expect(stats.uniqueStays <= stats.stayCount)
        #expect(stats.journeysByMode.values.reduce(0, +) == stats.journeyCount)
        let byMode = stats.distanceByMode.values.reduce(0, +)
        #expect(abs(byMode - stats.totalDistanceKm) < 0.001)
        #expect(!stats.visitedCountryCodes.contains("US") || mine.contains { $0.name.contains("Pacific") },
                "US counts only because of the road trip, never from returning home")
    }
}
