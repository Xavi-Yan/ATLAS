import Foundation
import SwiftData
import Testing
@testable import Atlas

@MainActor
@Suite("Persistence and relationships")
struct PersistenceTests {
    @Test func recordsPersistWithRelationships() throws {
        let container = try Fixture.container()
        let context = ModelContext(container)
        let trip = Fixture.trip("Japan", "2027-06-01", "2027-06-10", in: context)
        let r = Fixture.place("Sushi", kind: .restaurant, city: "Tokyo", cc: "JP", tz: "Asia/Tokyo", cuisine: "Sushi", in: context)
        let dining = DiningVisit(place: r, day: Fixture.day("2027-06-02"), status: .visited)
        dining.rating = 5
        dining.favoriteDishes = ["Otoro", "Uni"]
        context.insert(dining)
        dining.trip = trip
        let memory = Memory(title: "Counter seats", text: "Watched the chef.", day: Fixture.day("2027-06-02"))
        context.insert(memory)
        memory.trip = trip
        memory.diningVisit = dining
        let asset = MediaAsset(kind: .photo, imageData: Data([0xFF, 0xD8, 0xFF]))
        context.insert(asset)
        asset.memory = memory
        try context.save()

        let fresh = ModelContext(container)
        let fetched = try #require(try fresh.fetch(FetchDescriptor<Trip>()).first)
        #expect(fetched.diningVisits.count == 1)
        let d = try #require(fetched.diningVisits.first)
        #expect(d.place?.name == "Sushi")
        #expect(d.favoriteDishes == ["Otoro", "Uni"])
        #expect(d.memories.first?.title == "Counter seats")
        #expect(d.memories.first?.media.first?.imageData == Data([0xFF, 0xD8, 0xFF]))
        #expect(fetched.memories.count == 1)
        #expect(r.diningVisits.count == 1, "Inverse relationship is maintained")
    }

    @Test func dateOnlyValuesStayDates() throws {
        let container = try Fixture.container()
        let context = ModelContext(container)
        let trip = Fixture.trip("T", "2027-12-31", "2028-01-02", in: context)
        try context.save()
        #expect(trip.startDayKey == "2027-12-31")
        #expect(trip.dayCount == 3)
    }

    @Test func deletingTripCascadesToItsRecordsButKeepsPlaces() throws {
        let container = try Fixture.container()
        let context = ModelContext(container)
        let trip = Fixture.trip("T", "2027-06-01", "2027-06-05", in: context)
        let a = Fixture.place("A", kind: .airport, city: "A", cc: "US", tz: "UTC", in: context)
        let b = Fixture.place("B", kind: .airport, city: "B", cc: "JP", tz: "UTC", in: context)
        Fixture.journey(trip, .flight, from: a, to: b, depart: ("2027-06-01", 9, 0), arrive: ("2027-06-01", 12, 0), in: context)
        let stay = Stay(place: b, category: .hotel, checkIn: Fixture.day("2027-06-01"), checkOut: Fixture.day("2027-06-03"))
        context.insert(stay); stay.trip = trip
        let visit = Visit(place: b, day: Fixture.day("2027-06-02")); context.insert(visit); visit.trip = trip
        let dining = DiningVisit(place: b, day: Fixture.day("2027-06-02")); context.insert(dining); dining.trip = trip
        let memory = Memory(title: "M", text: "", day: Fixture.day("2027-06-02")); context.insert(memory)
        memory.trip = trip; memory.visit = visit
        let asset = MediaAsset(kind: .artwork, artworkKey: "aurora"); context.insert(asset); asset.memory = memory
        try context.save()

        context.delete(trip)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<Trip>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Journey>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Stay>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Visit>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<DiningVisit>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Memory>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<MediaAsset>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Place>()) == 2, "Places are reusable identities")
    }

    @Test func deletingOneRecordKeepsTheTrip() throws {
        let container = try Fixture.container()
        let context = ModelContext(container)
        let trip = Fixture.trip("T", "2027-06-01", "2027-06-05", in: context)
        let p = Fixture.place("P", kind: .attraction, city: "Rome", cc: "IT", tz: "UTC", in: context)
        let visit = Visit(place: p, day: Fixture.day("2027-06-02")); context.insert(visit); visit.trip = trip
        let memory = Memory(title: "M", text: "", day: Fixture.day("2027-06-02")); context.insert(memory)
        memory.trip = trip; memory.visit = visit
        try context.save()
        context.delete(visit)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<Trip>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<Memory>()) == 0, "Memories attached to a record go with it")
        #expect(trip.visits.isEmpty)
    }

    @Test func catalogPlacesAreDeduplicated() throws {
        let context = ModelContext(try Fixture.container())
        let entry = try #require(PlaceCatalog.shared.search("Tokyo", kinds: [.city]).first)
        let first = PlaceResolver.place(for: entry, in: context)
        let second = PlaceResolver.place(for: entry, in: context)
        #expect(first === second)
        #expect(try context.fetchCount(FetchDescriptor<Place>()) == 1)
    }
}

@MainActor
@Suite("Sample data", .serialized)
struct SeedingTests {
    private func freshDefaults() -> UserDefaults {
        let name = "atlas.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func seedsOnceAndNeverDuplicates() throws {
        let context = ModelContext(try Fixture.container())
        let defaults = freshDefaults()
        let today = Fixture.day("2027-06-15")
        #expect(SampleDataSeeder.seedIfNeeded(context: context, today: today, defaults: defaults))
        let trips = try context.fetchCount(FetchDescriptor<Trip>())
        let places = try context.fetchCount(FetchDescriptor<Place>())
        #expect(trips >= 4)

        #expect(!SampleDataSeeder.seedIfNeeded(context: context, today: today, defaults: defaults))
        // Even if the version flag is lost, existing sample trips prevent a second copy.
        let wiped = freshDefaults()
        #expect(!SampleDataSeeder.seedIfNeeded(context: context, today: today, defaults: wiped))
        #expect(try context.fetchCount(FetchDescriptor<Trip>()) == trips)
        #expect(try context.fetchCount(FetchDescriptor<Place>()) == places)
    }

    @Test func sampleDataMeetsTheBrief() throws {
        let context = ModelContext(try Fixture.container())
        let today = Fixture.day("2027-03-10")
        SampleDataSeeder.seedIfNeeded(context: context, today: today, defaults: freshDefaults())
        let trips = try context.fetch(FetchDescriptor<Trip>())
        let selection = TripSelector.select(from: trips, manualID: nil, today: today)
        #expect(selection.trip?.name == "Japan Discovery")
        #expect(selection.lifecycle == .upcoming)

        // Nothing in a future trip may look as if it already happened.
        for trip in trips where trip.lifecycle(today: today) == .upcoming {
            #expect(trip.journeys.allSatisfy { $0.status == .planned || $0.status == .booked }, "\(trip.name)")
            #expect(trip.stays.allSatisfy { $0.bookingStatus == .planned || $0.bookingStatus == .booked }, "\(trip.name)")
            #expect(trip.visits.allSatisfy { $0.status == .planned }, "\(trip.name)")
            #expect(trip.diningVisits.allSatisfy { $0.status == .planned && $0.rating == nil }, "\(trip.name)")
            #expect(trip.memories.isEmpty, "\(trip.name)")
        }

        let completeDining = trips.filter(\.isMine).flatMap(\.diningVisits).filter { $0.isConfirmed && $0.rating != nil && !$0.memories.isEmpty }
        #expect(completeDining.count >= 2)
        #expect(trips.contains { $0.isMine && $0.lifecycle(today: today) == .upcoming && $0.name.contains("New York") })
        #expect(trips.contains { $0.isMine && $0.journeys.contains { $0.mode == .drive } && $0.lifecycle(today: today) == .past })
        #expect(try context.fetchCount(FetchDescriptor<FriendProfile>()) >= 3)
        #expect(trips.contains { !$0.isMine })
        // Every journey's route is honestly labelled.
        for j in trips.flatMap(\.journeys) where j.mode == .flight {
            #expect(j.routeGeometry?.source == .greatCircle || j.routeGeometry?.source == .recorded)
        }
    }

    @Test("Japan has the same dates and stays the next trip, whenever a judge opens Atlas",
          arguments: ["2026-12-21", "2027-02-08", "2027-03-01", "2027-03-31", "2027-05-18"])
    func japanDatesAreFixed(launch: String) throws {
        let context = ModelContext(try Fixture.container())
        let today = Fixture.day(launch)
        SampleDataSeeder.seed(context: context, today: today)
        let trips = try context.fetch(FetchDescriptor<Trip>())
        let japan = try #require(TripSelector.select(from: trips, manualID: nil, today: today).trip)
        #expect(japan.name == "Japan Discovery")
        #expect(japan.startDayKey == "2027-05-19" && japan.endDayKey == "2027-05-28")
        #expect(trips.first { $0.sampleKey == "newyork" }?.startDayKey == "2027-06-17")
        let train = try #require(japan.journeys.first { $0.serviceNumber == "Nozomi 225" })
        #expect(train.departureDay.weekdayName == "Sunday")
        #expect(train.canReportDelay(today: today))
    }

    @Test func japanMovesOnAYearOnceItsDatesHavePassed() {
        for launch in ["2027-05-19", "2027-05-24", "2027-12-01"] {
            #expect(SampleDataSeeder.upcomingJapanStart(today: Fixture.day(launch)).string == "2028-05-17")
        }
    }

    @Test func removingSampleDataLeavesUserData() throws {
        let context = ModelContext(try Fixture.container())
        let defaults = freshDefaults()
        SampleDataSeeder.seedIfNeeded(context: context, today: Fixture.day("2027-06-15"), defaults: defaults)
        let mine = Fixture.trip("My own trip", "2027-08-01", "2027-08-03", in: context)
        try context.save()
        SampleDataSeeder.removeSampleData(context: context, defaults: defaults)
        let remaining = try context.fetch(FetchDescriptor<Trip>())
        #expect(remaining.map(\.id) == [mine.id])
        #expect(try context.fetchCount(FetchDescriptor<FriendProfile>()) == 0)
    }
}

@MainActor
@Suite("Offline resources")
struct OfflineTests {
    @Test func worldMapLoadsFromTheBundle() {
        let atlas = WorldAtlas.shared
        #expect(atlas.isLoaded)
        #expect(atlas.countries.count > 150)
        #expect(atlas.countryName(for: "JP") == "Japan")
        #expect(!atlas.landLowDetail.isEmpty)
    }

    @Test func placeSearchWorksWithoutNetwork() {
        let catalog = PlaceCatalog.shared
        #expect(catalog.search("tokyo", kinds: [.city]).first?.name == "Tokyo")
        #expect(catalog.search("NRT", kinds: [.airport]).contains { $0.code == "NRT" })
        #expect(catalog.search("zurich hb", kinds: [.station]).contains { $0.name == "Zürich HB" }, "Diacritic-insensitive")
    }

    @Test func greatCircleRouteIsGeodesic() {
        let iah = GeoCoordinate(29.98, -95.34)
        let nrt = GeoCoordinate(35.77, 140.39)
        let path = Geo.greatCircle(iah, nrt)
        #expect(path.count > 10)
        // A great circle from Houston to Tokyo arcs far north of both endpoints.
        #expect((path.map(\.latitude).max() ?? 0) > 50)
        let km = Geo.distanceKm(iah, nrt)
        #expect(abs(km - 10_700) < 300)
    }

    @Test func projectionRoundTrips() {
        let c = GeoCoordinate(48.8566, 2.3522)
        let back = MapProjection.unproject(MapProjection.project(c))
        #expect(abs(back.latitude - c.latitude) < 1e-6)
        #expect(abs(back.longitude - c.longitude) < 1e-6)
    }
}
