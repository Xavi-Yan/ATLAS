import Foundation
import SwiftData
import Testing
@testable import Atlas

/// A trip built from plain values, so each test shows exactly what it checks.
@MainActor
private struct Board {
    var trip = PlannedTrip(startDay: DayKey("2027-05-19")!, endDay: DayKey("2027-05-28")!, stays: [], legs: [], plans: [])
    static let tokyoTime = TimeZone(identifier: "Asia/Tokyo")!

    static let houston = spot("George Bush Intercontinental", "Houston", 29.98, -95.34, airport: true, cc: "US")
    static let narita = spot("Narita International", "Tokyo", 35.772, 140.393, airport: true)
    static let haneda = spot("Tokyo Haneda", "Tokyo", 35.549, 139.780, airport: true)
    static let itami = spot("Osaka Itami", "Osaka", 34.786, 135.438, airport: true)
    static let tokyoHotel = spot("Park Hyatt Tokyo", "Tokyo", 35.686, 139.691)
    static let kyotoHotel = spot("Hiiragiya Ryokan", "Kyoto", 35.010, 135.764)
    static let osakaHotel = spot("Conrad Osaka", "Osaka", 34.693, 135.494)
    static let tokyoStation = spot("Tokyo Station", "Tokyo", 35.681, 139.767)
    static let kyotoStation = spot("Kyoto Station", "Kyoto", 34.986, 135.759)
    static let osakaStation = spot("Osaka Station", "Osaka", 34.702, 135.496)

    static func spot(_ name: String, _ city: String, _ lat: Double, _ lon: Double, airport: Bool = false, cc: String = "JP") -> PlannedTrip.Spot {
        .init(name: name, city: city, cityKey: "\(city.lowercased())|\(cc)", coordinate: GeoCoordinate(lat, lon), isAirport: airport)
    }

    static func day(_ d: Int) -> DayKey { DayKey(year: 2027, month: 5, day: d) }

    @discardableResult
    mutating func stay(_ spot: PlannedTrip.Spot, _ from: Int, _ to: Int, rule: ArrivalRule? = nil) -> PlannedTrip.Stay {
        let s = PlannedTrip.Stay(id: UUID(), symbol: "bed.double.fill", spot: spot, checkIn: Self.day(from), checkOut: Self.day(to), timeZone: Self.tokyoTime, arrivalRule: rule)
        trip.stays.append(s)
        return s
    }

    @discardableResult
    mutating func leg(_ title: String, _ mode: TravelMode, _ from: PlannedTrip.Spot, _ to: PlannedTrip.Spot, _ d: Int, _ dep: (Int, Int), _ d2: Int, _ arr: (Int, Int)) -> PlannedTrip.Leg {
        func zone(_ s: PlannedTrip.Spot) -> TimeZone { s.city == "Houston" ? TimeZone(identifier: "America/Chicago")! : Self.tokyoTime }
        let l = PlannedTrip.Leg(id: UUID(), title: title, mode: mode, origin: from, destination: to, departDay: Self.day(d), arriveDay: Self.day(d2),
                                departure: Self.day(d).date(hour: dep.0, minute: dep.1, in: zone(from)), arrival: Self.day(d2).date(hour: arr.0, minute: arr.1, in: zone(to)),
                                departureTimeZone: zone(from), arrivalTimeZone: zone(to))
        trip.legs.append(l)
        return l
    }

    mutating func plan(_ name: String, _ d: Int, _ h: Int, _ m: Int = 0) {
        trip.plans.append(.init(ref: .visit(UUID()), name: name, symbol: "tree", day: Self.day(d), time: Self.day(d).date(hour: h, minute: m, in: Self.tokyoTime), timeZone: Self.tokyoTime))
    }

    /// Houston, Tokyo 20–23, Kyoto 23–25, Osaka 25–28, Houston, with every leg planned.
    static func complete(tokyo: (Int, Int) = (20, 23), kyoto: (Int, Int)? = (23, 25), osaka: (Int, Int)? = (25, 28), train: (Int, Int, Int)? = (23, 11, 13),
                         toOsaka: Bool = true, homeFrom: PlannedTrip.Spot = haneda, homeAt: (Int, Int) = (18, 50)) -> Board {
        var b = Board()
        b.leg("UA 7", .flight, houston, narita, 19, (10, 50), 20, (14, 25))
        b.stay(tokyoHotel, tokyo.0, tokyo.1)
        if let train { b.leg("Nozomi 225", .train, tokyoStation, kyotoStation, train.0, (train.1, 0), train.0, (train.2, 15)) }
        if let kyoto { b.stay(kyotoHotel, kyoto.0, kyoto.1) }
        if toOsaka { b.leg("Special Rapid", .train, kyotoStation, osakaStation, 25, (11, 30), 25, (12, 0)) }
        if let osaka { b.stay(osakaHotel, osaka.0, osaka.1) }
        b.leg("JL 112", .flight, itami, haneda, 28, (12, 0), 28, (13, 10))
        b.leg("NH 114", .flight, homeFrom, houston, 28, homeAt, 28, (16, 40))
        return b
    }

    var warnings: [PlanWarning] { PlanCheck.warnings(in: trip, today: DayKey("2026-12-25")!) }
    var kinds: [PlanWarning.Kind] { warnings.map(\.kind) }
}

@MainActor
@Suite("Check My Plan")
struct PlanCheckTests {
    // MARK: Nights

    @Test func completeTripHasNothingToCheck() {
        #expect(Board.complete().warnings.isEmpty, "The night on the plane isn't a gap")
    }

    @Test func hotelStartingADayLateNamesTheNightAndOffersTheFix() throws {
        let b = Board.complete(kyoto: (24, 25))
        let w = try #require(b.warnings.first)
        #expect(b.warnings.count == 1)
        #expect(w.title == "No stay planned for Sun, May 23 in Kyoto")
        #expect(w.items.map(\.title) == ["Nozomi 225", "Hiiragiya Ryokan"])
        #expect(w.fix == .init(stayID: b.trip.stays[1].id, edge: .checkIn, day: Board.day(23)))
        #expect(w.fix?.title == "Change check-in to May 23")
    }

    @Test func applyingTheFixClearsTheWarning() throws {
        let b = Board.complete(kyoto: (24, 25))
        var stay = b.trip.stays[1]
        stay.checkIn = try #require(b.warnings.first?.fix?.day)
        #expect(PlanCheck.warnings(in: b.trip.with(stay), today: Board.day(1)).isEmpty)
    }

    @Test func hotelEndingADayEarlyOffersCheckOut() throws {
        let w = try #require(Board.complete(kyoto: (23, 24)).warnings.first)
        #expect(w.title == "No stay planned for Mon, May 24 in Kyoto")
        #expect(w.fix?.edge == .checkOut && w.fix?.day == Board.day(25))
    }

    @Test func missingHotelIsOneWarningForAllItsNights() throws {
        let b = Board.complete(osaka: nil)
        let w = try #require(b.warnings.first)
        #expect(b.warnings.count == 1)
        #expect(w.title == "No stay planned for May 25–27 in Osaka")
        #expect(w.nights == .init(checkIn: Board.day(25), checkOut: Board.day(28)))
        #expect(w.fix == nil)
    }

    @Test func gapBetweenTwoHotelsInOneCityHasNoSingleAnswer() throws {
        var b = Board.complete(tokyo: (20, 21))
        b.stay(Board.spot("The Tokyo Station Hotel", "Tokyo", 35.681, 139.766), 22, 23)
        let w = try #require(b.warnings.first)
        #expect(b.kinds == [.noStay])
        #expect(w.items.count == 2 && w.fix == nil)
    }

    @Test func tripWithoutAnyStayStaysQuiet() {
        var b = Board()
        b.leg("UA 7", .flight, Board.houston, Board.narita, 19, (10, 50), 20, (14, 25))
        #expect(b.warnings.isEmpty)
    }

    @Test func nightsBeforeLeavingAndAfterReturningAreAtHome() {
        var b = Board()
        b.leg("UA 7", .flight, Board.houston, Board.haneda, 21, (10, 50), 22, (14, 25))
        b.stay(Board.tokyoHotel, 22, 25)
        b.leg("NH 114", .flight, Board.haneda, Board.houston, 25, (18, 50), 25, (16, 40))
        #expect(b.warnings.isEmpty)
    }

    @Test func pastNightsOfACurrentTripAreNotReported() {
        #expect(PlanCheck.warnings(in: Board.complete(kyoto: (24, 25)).trip, today: Board.day(24)).isEmpty)
    }

    // MARK: Stays

    @Test func overlappingStays() throws {
        let w = try #require(Board.complete(tokyo: (20, 24)).warnings.first)
        #expect(w.kind == .staysOverlap && w.title == "Two stays on Sun, May 23")
    }

    @Test func twoRoomsInOneHotelAreFine() {
        var b = Board.complete()
        b.stay(Board.kyotoHotel, 23, 25)
        #expect(b.warnings.isEmpty)
    }

    @Test func missingTrainBetweenNearbyCities() throws {
        let b = Board.complete(toOsaka: false)
        #expect(b.warnings.map(\.title) == ["No transport planned from Kyoto to Osaka"], "Arriving in Kyoto, 43 km away, isn't arriving in Osaka")
    }

    @Test func dayTripDoesNotCountAsGettingThere() {
        var b = Board.complete(toOsaka: false)
        b.leg("Out", .train, Board.kyotoStation, Board.osakaStation, 24, (9, 0), 24, (9, 30))
        b.leg("Back", .train, Board.osakaStation, Board.kyotoStation, 24, (18, 0), 24, (18, 30))
        #expect(b.kinds == [.noTransport])
    }

    @Test func dayTripFromAHotelIsFine() {
        var b = Board.complete()
        b.leg("Out", .train, Board.osakaStation, Board.kyotoStation, 26, (9, 0), 26, (9, 30))
        b.leg("Back", .train, Board.kyotoStation, Board.osakaStation, 26, (18, 0), 26, (18, 30))
        b.plan("Nara Park", 27, 10)
        #expect(b.warnings.isEmpty)
    }

    @Test func trainADayAfterCheckIn() throws {
        let w = try #require(Board.complete(train: (24, 11, 13)).warnings.first)
        #expect(w.title == "You reach Kyoto a day after check-in")
        #expect(w.fix?.day == Board.day(24))
    }

    @Test func hotelBookedForTheDayTheFlightLeaves() throws {
        let w = try #require(Board.complete(tokyo: (19, 23)).warnings.first)
        #expect(w.kind == .arrivesAfterCheckIn && w.fix?.day == Board.day(20))
    }

    @Test func arrivingAfterTheHotelsLateTime() throws {
        let rule = ArrivalRule(minutes: 22 * 60, line: "Arrivals after 10 p.m. require advance notice.")
        var b = Board()
        b.stay(Board.tokyoHotel, 20, 23)
        b.stay(Board.kyotoHotel, 23, 25, rule: rule)
        b.leg("Late train", .train, Board.tokyoStation, Board.kyotoStation, 23, (20, 30), 23, (22, 45))
        let w = try #require(b.warnings.first { $0.kind == .lateArrival })
        #expect(w.title.replacingOccurrences(of: "\u{202F}", with: " ") == "You arrive in Kyoto after 10:00 PM")
        #expect(w.detail.contains(rule.line))
        b.trip.legs.removeAll()
        b.leg("Earlier train", .train, Board.tokyoStation, Board.kyotoStation, 23, (19, 0), 23, (21, 15))
        #expect(!b.kinds.contains(.lateArrival))
    }

    // MARK: Journeys

    @Test func connectionThatLeavesTooEarly() {
        #expect(Board.complete(homeAt: (12, 45)).kinds == [.journeysClash])
    }

    @Test func connectionFromAnotherAirport() throws {
        let w = try #require(Board.complete(homeFrom: Board.narita).warnings.first)
        #expect(w.title == "NH 114 leaves from a different airport")
        #expect(w.detail.contains("Tokyo Haneda") && w.detail.contains("Narita International"))
    }

    @Test func arrivingAndLeavingFromDifferentAirportsDaysApartIsFine() {
        #expect(!Board.complete().kinds.contains(.airportChange), "NRT in, HND out")
    }

    @Test func planDuringAJourney() {
        var b = Board.complete()
        b.plan("Kiyomizu-dera", 23, 12)
        #expect(b.warnings.map(\.title) == ["Kiyomizu-dera is planned while you're traveling"])
    }

    // MARK: In a form

    @Test func formsOnlyShowWhatTheEntryChanges() {
        var b = Board.complete(tokyo: (20, 24), homeFrom: Board.narita)
        let tokyo = b.trip.stays[0].ref, osaka = b.trip.stays[2].ref
        #expect(PlanCheck.warnings(for: tokyo, in: b.trip, today: Board.day(1)).map(\.kind) == [.staysOverlap])
        #expect(PlanCheck.warnings(for: osaka, in: b.trip, today: Board.day(1)).isEmpty)
        // The first hotel of a new trip: later nights simply aren't planned yet.
        b = Board()
        b.leg("UA 7", .flight, Board.houston, Board.narita, 19, (10, 50), 20, (14, 25))
        let first = b.stay(Board.tokyoHotel, 20, 23)
        #expect(b.kinds == [.noStay])
        #expect(PlanCheck.warnings(for: first.ref, in: b.trip, today: Board.day(1)).isEmpty)
    }

    // MARK: Saved trips

    @Test func sampleTripsHaveOneThingToCheck() throws {
        let container = try Fixture.container()
        SampleDataSeeder.seed(context: container.mainContext, today: .today())
        let trips = try container.mainContext.fetch(FetchDescriptor<Trip>())
        for trip in trips where trip.isMine {
            let found = PlanCheck.warnings(in: trip.plannedTrip, today: .distantPast).map(\.title)
            #expect(found == (trip.sampleKey == "japan" ? ["No stay planned for May 25–27 in Osaka"] : []), "\(trip.name): \(found)")
            #expect(trip.planWarnings(today: trip.endDay.adding(days: 1)).isEmpty, "Finished trips aren't checked")
        }
        #expect(trips.filter { !$0.isMine }.allSatisfy { $0.planWarnings(today: .distantPast).isEmpty }, "Friends' trips aren't checked")
    }

    @Test func hiddenWarningsAreSavedAndReturnWhenDatesChange() throws {
        let japan = try Japan()
        let warning = try #require(japan.trip.planWarnings(today: .distantPast).first)
        japan.trip.hiddenWarnings.insert(warning.id)
        try japan.container.mainContext.save()
        #expect(japan.trip.hiddenWarnings == [warning.id])
        japan.trip.endDay = japan.trip.endDay.adding(days: 1)
        japan.trip.journeys.filter { $0.departureDay == japan.trip.endDay.adding(days: -1) }.forEach { $0.status = .cancelled }
        let changed = try #require(japan.trip.planWarnings(today: .distantPast).first { $0.kind == .noStay })
        #expect(!japan.trip.hiddenWarnings.contains(changed.id))
    }

    @Test func cancelledStaysLeaveAGap() throws {
        let japan = try Japan()
        japan.trip.stays.first { $0.name == "Hiiragiya Ryokan" }?.bookingStatus = .cancelled
        #expect(japan.trip.planWarnings(today: .distantPast).contains { $0.title == "No stay planned for May 23–24 in Kyoto" })
    }

    // MARK: Plans Changed

    @Test func delayPastTheHotelsTimeIsPointedOut() throws {
        let japan = try Japan()
        let ryokan = try #require(japan.trip.stays.first { $0.name == "Hiiragiya Ryokan" })
        #expect(ryokan.arrivalRule?.minutes == 18 * 60)
        #expect(japan.plan(180).lateArrivals.isEmpty, "16:15 is early enough")
        #expect(japan.plan(285).lateArrivals.isEmpty, "18:00 exactly is not after 18:00")
        #expect(japan.plan(300).lateArrivals.map(\.name) == ["Hiiragiya Ryokan"])
        ryokan.checkInTime = nil
        #expect(japan.plan(300).lateArrivals.count == 1, "Works without a check-in time")
        ryokan.arrivalRule = nil
        #expect(japan.plan(300).lateArrivals.isEmpty)
    }
}
