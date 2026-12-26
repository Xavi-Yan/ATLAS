import Foundation
import SwiftData
import Testing
@testable import Atlas

/// Labels by looking for words, so the flow can be tested without a language model.
private struct ScriptedLabeler: BookingLabeler {
    var answer = BookingKind.booking
    var dateRole: @Sendable (String) -> BookingDateRole = { line in
        let l = line.lowercased()
        return l.contains("cancel") ? .deadline : l.contains("check-in") || l.contains("arriv") ? .checkIn : l.contains("check-out") || l.contains("depart") ? .checkOut : .other
    }
    var fails = false
    struct Failure: Error {}

    func kind(of message: String) async throws -> BookingKind { if fails { throw Failure() }; return answer }
    func role(ofDateIn marked: String, message: String) async throws -> BookingDateRole { dateRole(marked) }
    func role(ofLine line: String, message: String) async throws -> BookingLineRole {
        let l = line.lowercased()
        return l.contains("after") || l.contains("late") ? .lateArrival : l.contains("check-in") ? .earliestCheckIn : l.contains("check-out") ? .checkOut : .other
    }
}

@MainActor
@Suite("Paste Confirmation")
struct BookingReaderTests {
    /// Keeps each test's store alive for as long as its records are used.
    private final class Keeper { var stores: [Japan] = [] }
    private let keeper = Keeper()

    private let start = DayKey("2027-05-19")!

    private func days(_ line: String) -> [[String]] { BookingText(line, tripStart: start).dates.map { $0.readings.map(\.string) } }

    @Test(arguments: [
        ("Check-in: Saturday, May 22, 2027 from 3:00 PM", ["2027-05-22"]),
        ("22 May 2027", ["2027-05-22"]), ("22nd of May 2027", ["2027-05-22"]), ("22-May-2027", ["2027-05-22"]),
        ("2027-05-22", ["2027-05-22"]), ("2027/05/22", ["2027-05-22"]), ("2027年5月22日", ["2027-05-22"]), ("5月22日（土）", ["2027-05-22"]),
        ("22/05/2027", ["2027-05-22"]), ("05/22/27", ["2027-05-22"]), ("Fri 22 May", ["2027-05-22"]), ("Sept. 3, 2027", ["2027-09-03"]),
        ("21–24 May 2027", ["2027-05-21", "2027-05-24"]), ("May 21 - 24, 2027", ["2027-05-21", "2027-05-24"]),
        ("21 May – 24 May 2027", ["2027-05-21", "2027-05-24"]), ("May 21, 2027 to May 24, 2027", ["2027-05-21", "2027-05-24"]), ("in 23MAY27 out 25MAY27", ["2027-05-23", "2027-05-25"]),
        ("31 June 2027", []), ("Room 12, floor 5", []), ("Call 03-5322-1234", []), ("Maybe 3 guests", []), ("Total 1,024.00", []),
    ])
    func findsDates(line: String, expected: [String]) {
        #expect(days(line).map { $0[0] } == expected)
        #expect(days(line).allSatisfy { $0.count == 1 })
    }

    @Test func datesWithTwoReadingsKeepBoth() {
        #expect(days("Arrival 05/06/2027") == [["2027-06-05", "2027-05-06"]])
        #expect(days("Arrival 05/05/2027") == [["2027-05-05"]])
        #expect(days("Arrival 05/06/2027\nDeparture 25/06/2027") == [["2027-06-05"], ["2027-06-25"]], "The second date settles the first")
    }

    @Test func missingYearComesFromTheTrip() {
        let newYear = DayKey("2027-12-29")!
        #expect(BookingText("Check-in 2 January", tripStart: newYear).dates[0].readings[0].string == "2028-01-02")
    }

    @Test(arguments: [
        ("Arrivals after 10 p.m. require advance notice.", [1320]), ("Between 15:00 and 21:00", [900, 1260]), ("22時以降", [1320]), ("午後10時半", [1350]),
        ("Closes at midnight", [1440]), ("From 3 PM", [900]), ("Until 1am", [60]), ("Room 12", []), ("3 nights", []), ("Open 24 hours", []), ("22h", [1320]), ("JPY 1,200", []),
    ])
    func findsTimes(line: String, expected: [Int]) {
        #expect(BookingText.times(in: line).map { $0[0] } == expected)
    }

    @Test func nightsAreNotConfusedWithCharges() {
        #expect(BookingText("25 May 2027, 4 nights", tripStart: start).nights?.count == 4)
        #expect(BookingText("a one-night charge applies", tripStart: start).nights == nil)
        #expect(BookingText("3泊4日", tripStart: start).nights?.count == 3)
    }

    private func session(_ message: String, _ labeler: ScriptedLabeler = ScriptedLabeler()) async throws -> (BookingSession, Japan) {
        let japan = try Japan()
        keeper.stores.append(japan)
        japan.trip.startDay = start
        japan.trip.endDay = DayKey("2027-05-28")!
        let session = BookingSession(trip: japan.trip, labeler: labeler)
        session.message = message
        await session.read()
        return (session, japan)
    }

    @Test func readsABooking() async throws {
        let (s, _) = try await session("Conrad Osaka\nCheck-in: Tue, May 25, 2027 from 3:00 PM\nCheck-out: Fri, May 28, 2027 by 11:00 AM\nFree cancellation until May 18, 2027\nArrivals after 10 p.m. require advance notice.")
        #expect(s.stage == .facts)
        #expect(s.facts.hotel?.value.id == "stay-conrad-osaka")
        #expect(s.facts.checkIn?.value.string == "2027-05-25")
        #expect(s.facts.checkOut?.value.string == "2027-05-28")
        #expect(s.facts.checkInTime?.value == 15 * 60 && s.facts.checkOutTime?.value == 11 * 60)
        #expect(s.facts.arrivalRule == ArrivalRule(minutes: 22 * 60, line: "Arrivals after 10 p.m. require advance notice."))
        #expect(s.facts.problems.isEmpty)
    }

    @Test func aCancellationDateIsNeverTheStay() async throws {
        // Even when the model says so.
        let (s, _) = try await session("Conrad Osaka\nArriving 25 May 2027, 4 nights\nCancel by 23 May 2027 to avoid a charge",
                                       ScriptedLabeler(dateRole: { $0.contains("Cancel") ? .checkOut : .checkIn }))
        #expect(s.facts.checkIn?.value.string == "2027-05-25")
        #expect(s.facts.checkOut?.value.string == "2027-05-29", "Counted from the nights")
    }

    @Test func disagreementsAreSaid() async throws {
        let wrongNights = try await session("Check-in 25 May 2027\nCheck-out 28 May 2027\n2 nights").0
        #expect(wrongNights.facts.problems == ["The message says 2 nights, but these dates are 3 nights."])
        let backwards = try await session("Conrad Osaka\nCheck-in 28 May 2027\nCheck-out 25 May 2027").0
        #expect(backwards.facts.checkIn == nil && backwards.facts.checkOut == nil && backwards.facts.problems.count == 1)
        let twice = try await session("Conrad Osaka\nCheck-in 25 May 2027\nCheck-in 26 May 2027").0
        #expect(twice.facts.checkIn == nil && twice.facts.problems.count == 1)
        let otherTrip = try await session("Check-in 25 August 2027\nCheck-out 28 August 2027").0
        #expect(otherTrip.facts.problems.first?.contains("outside this trip") == true)
    }

    @Test func aRangeIsReadInOrder() async throws {
        for line in ["25–28 May 2027", "25 May 2027 - 28 May 2027 (3 nights)", "May 25, 2027 to May 28, 2027", "Tue 25 May 2027 → Fri 28 May 2027"] {
            let (s, _) = try await session("Conrad Osaka\n\(line)", ScriptedLabeler(dateRole: { _ in .checkIn }))
            #expect(s.facts.checkIn?.value.string == "2027-05-25" && s.facts.checkOut?.value.string == "2027-05-28", "\(line)")
        }
        let (s, _) = try await session("Conrad Osaka\nChanged from 25 May 2027, now 26 May 2027", ScriptedLabeler(dateRole: { _ in .checkIn }))
        #expect(s.facts.checkIn == nil && !s.facts.problems.isEmpty)
    }

    @Test func aLineAboutArrivingLateBeatsAClosingTime() async throws {
        let (s, _) = try await session("Check-in 25 May 2027\nCheck-out 28 May 2027\nCheck-in from 16:00\nReception open 24 hours\n4:00 PM\nIf you arrive after 22:00, call us")
        #expect(s.facts.arrivalRule?.minutes == 22 * 60 && s.facts.checkInTime?.value == 16 * 60)
    }

    @Test func asksHowDatesAreWritten() async throws {
        let (s, _) = try await session("Arrival 05/06/2027\nDeparture 07/06/2027")
        #expect(s.needsDateOrder)
        s.dayFirst = true
        #expect(s.facts.checkIn?.value.string == "2027-06-05" && s.facts.checkOut?.value.string == "2027-06-07")
        s.dayFirst = false
        #expect(!s.needsDateOrder)
        #expect(s.facts.checkIn?.value.string == "2027-05-06")
    }

    @Test func declinesOtherMessages() async throws {
        for answer in [BookingKind.ticket, .activity, .other] {
            guard case .declined = try await session("Nozomi 225, 21 May 2027 11:00", ScriptedLabeler(answer: answer)).0.stage else {
                Issue.record("Should have declined")
                return
            }
        }
        guard case .declined = try await session("anything", ScriptedLabeler(fails: true)).0.stage else {
            Issue.record("A failure should be explained")
            return
        }
    }

    @Test func theSampleStartsADayLateAndFixingItClearsTheTrip() async throws {
        let japan = try Japan()
        let gap = try #require(japan.trip.planWarnings(today: .distantPast).first?.nights)
        let session = BookingSession(trip: japan.trip, labeler: ScriptedLabeler())
        session.message = BookingSession.sample(for: japan.trip)
        await session.read()
        let checkIn = try #require(session.facts.checkIn?.value), checkOut = try #require(session.facts.checkOut?.value)
        #expect(checkIn == gap.checkIn.adding(days: 1) && checkOut == gap.checkOut)
        #expect(session.facts.arrivalRule?.minutes == 22 * 60 && session.facts.problems.isEmpty)

        let hotel = try #require(session.facts.hotel?.value)
        var draft = PlannedTrip.Stay(id: UUID(), symbol: "bed.double.fill", spot: .init(hotel), checkIn: checkIn, checkOut: checkOut,
                                     timeZone: TimeZone(identifier: hotel.tz)!, arrivalRule: session.facts.arrivalRule)
        let warnings = PlanCheck.warnings(for: draft.ref, in: japan.trip.plannedTrip.with(draft), today: .distantPast)
        #expect(warnings.map(\.kind) == [.noStay])
        draft.checkIn = try #require(warnings.first?.fix?.day)
        #expect(PlanCheck.warnings(in: japan.trip.plannedTrip.with(draft), today: .distantPast).isEmpty)
    }
}

/// Asks the real on-device model, so it only runs where Apple Intelligence is ready.
@MainActor
@Suite("Paste Confirmation with Apple Intelligence", .enabled(if: RescueAI.isReady), .serialized)
struct BookingReaderLiveTests {
    @Test func readsTheSample() async throws {
        let japan = try Japan()
        let session = BookingSession(trip: japan.trip, labeler: OnDeviceBookingLabeler())
        session.message = BookingSession.sample(for: japan.trip)
        await session.read()
        #expect(session.facts.hotel?.value.id == "stay-conrad-osaka")
        #expect(session.facts.checkIn != nil && session.facts.checkOut != nil && session.facts.problems.isEmpty)
        #expect(session.facts.arrivalRule?.minutes == 22 * 60)
    }

    @Test(arguments: ["E-ticket: Nozomi 225, Tokyo to Kyoto\nDeparts 21 May 2027 11:00, arrives 13:15\nCar 7 seat 12E",
                      "Your table at Kikunoi is confirmed\nSunday, May 23, 2027 at 7:00 PM\nParty of 2"])
    func declinesOtherBookings(message: String) async throws {
        let japan = try Japan()
        let session = BookingSession(trip: japan.trip, labeler: OnDeviceBookingLabeler())
        session.message = message
        await session.read()
        guard case .declined = session.stage else {
            Issue.record("Should have declined")
            return
        }
    }
}
