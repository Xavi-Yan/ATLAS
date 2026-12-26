import Foundation
import SwiftData
import Testing
@testable import Atlas

/// Answers like the language model would, without needing one.
private struct ScriptedReader: RescueReader {
    var reading = TimingReading(evidence: "", kind: "nothing about lateness", hours: 0, minutes: 0, clock: "")
    var journeyIndex: Int?
    var keeps: @Sendable ([String]) -> Set<Int> = { _ in [] }
    var choiceIndex: Int?
    var wording: String?
    var fails = false
    struct Failure: Error {}

    func timing(of message: String) async throws -> TimingReading { if fails { throw Failure() }; return reading }
    func journey(in message: String, opened: String, all: [String]) async throws -> Int? { journeyIndex }
    func keptStops(in message: String, stops: [String]) async throws -> Set<Int> { keeps(stops) }
    func choice(in reply: String, stop: String, options: [String]) async throws -> Int? { choiceIndex }
    func explain(facts: [String]) async throws -> String { if let wording { return wording }; throw Failure() }
}

/// The sample Japan trip. Keeps its container alive for as long as the records are used.
@MainActor
struct Japan {
    let container: ModelContainer
    let trip: Trip
    let train: Journey
    var temple: Visit { trip.visits.first { $0.name == "Kiyomizu-dera" }! }
    var dinner: DiningVisit { trip.diningVisits.first { $0.name == "Kikunoi Honten" }! }
    var rescue: RescueJourney { train.rescueJourney! }

    init() throws {
        container = try Fixture.container()
        SampleDataSeeder.seed(context: container.mainContext, today: .today())
        trip = try #require(try container.mainContext.fetch(FetchDescriptor<Trip>()).first { $0.sampleKey == "japan" })
        train = try #require(trip.journeys.first { $0.serviceNumber == "Nozomi 225" })
    }

    func plan(_ delay: Int, keep: Set<ItineraryRef> = []) -> RescuePlan {
        TripRescue.plan(journey: rescue, delayMinutes: delay, keep: keep, trip: trip.rescueTrip)
    }

    func clock(_ date: Date?) -> String {
        guard let date else { return "none" }
        let (h, m) = TimeMath.hourMinute(of: date, in: TimeZone(identifier: "Asia/Tokyo")!)
        return String(format: "%02d:%02d", h, m)
    }
}

@MainActor
@Suite("Trip Rescue")
struct TripRescueTests {
    // MARK: Finding the conflict

    @Test func threeHoursLateMissesTheTempleAndKeepsDinner() throws {
        let japan = try Japan()
        let plan = japan.plan(180)
        #expect(japan.clock(plan.newArrival) == "16:15")
        #expect(plan.findings.map(\.effect) == [.lateCheckIn, .missed, .fits])
        #expect(plan.flexible?.ref == .visit(japan.temple.id))
        #expect(plan.needsAttention.isEmpty)
        #expect(plan.options.map(\.kind) == [.nextDaySameTime, .laterSameDay, .nextDayAnytime, .skip])
        #expect(plan.recommended?.kind == .nextDaySameTime)
        #expect(plan.recommended?.day == japan.temple.day.adding(days: 1))
        #expect(japan.clock(plan.recommended?.time) == "16:00")
        #expect(japan.clock(plan.options[1].time) == "17:15")
        #expect(plan.options[2].time == nil)
    }

    @Test func smallDelayChangesNothing() throws {
        let japan = try Japan()
        let plan = japan.plan(45)
        #expect(plan.flexible == nil && plan.options.isEmpty && plan.recommended == nil)
        #expect(plan.findings.allSatisfy { $0.effect == .fits })
    }

    @Test func arrivingJustBeforeIsAWarningNotAConflict() throws {
        let plan = try Japan().plan(150)
        #expect(plan.findings[1].effect == .tight(minutes: 15))
        #expect(plan.flexible == nil)
    }

    @Test func arrivingExactlyOnTimeForAStopIsNotMissed() throws {
        #expect(try Japan().plan(165).findings[1].effect == .tight(minutes: 0))
    }

    @Test func keepingTheTempleSuggestsLaterTheSameDay() throws {
        let japan = try Japan()
        let plan = japan.plan(180, keep: [.visit(japan.temple.id)])
        #expect(plan.recommended?.kind == .laterSameDay)
    }

    @Test func missedReservationIsNeverMoved() throws {
        let japan = try Japan()
        let plan = japan.plan(375, keep: [.dining(japan.dinner.id), .visit(japan.temple.id)])
        #expect(plan.needsAttention.map(\.name) == ["Kikunoi Honten"])
        #expect(plan.flexible?.ref == .visit(japan.temple.id))
        #expect(!plan.options.contains { $0.kind == .laterSameDay }, "No time is left that day")
    }

    @Test func reservationMovesOnlyWhenTheTravelerAllowsIt() throws {
        let japan = try Japan()
        let plan = japan.plan(375, keep: [.visit(japan.temple.id)])
        #expect(plan.flexible?.name == "Kikunoi Honten")
        #expect(plan.options.allSatisfy { $0.detail.contains("booking yourself") })
    }

    @Test func busySlotsAreNotOffered() throws {
        let japan = try Japan()
        let next = japan.temple.day.adding(days: 1)
        japan.trip.visits.first { $0.name == "Kinkaku-ji" }!.time = next.date(hour: 15, minute: 30, in: japan.temple.timeZone)
        let plan = japan.plan(180)
        #expect(!plan.options.contains { $0.kind == .nextDaySameTime })
        #expect(plan.recommended?.kind == .laterSameDay)
    }

    @Test func plansOnlyMoveToDaysInTheSameCity() throws {
        let japan = try Japan()
        let temple = try #require(japan.trip.rescueTrip.stops.first { $0.ref == .visit(japan.temple.id) })
        // Kyoto nights are day 5 and 6; on day 7 the trip moves on to Osaka.
        #expect(TripRescue.daysInSameCity(after: temple, trip: japan.trip.rescueTrip) == [japan.temple.day.adding(days: 1)])
    }

    @Test func arrivalAfterMidnightAffectsTheNextMorning() throws {
        let japan = try Japan()
        let osaka = try #require(japan.trip.journeys.first { $0.serviceNumber == "Special Rapid" }?.rescueJourney)
        let plan = TripRescue.plan(journey: osaka, delayMinutes: 720, keep: [], trip: japan.trip.rescueTrip)
        #expect(plan.newArrivalDay == osaka.arrivalDay.adding(days: 1))
        #expect(plan.findings.filter { $0.effect == .missed }.count == 3)
        #expect(TripRescue.previewDays(plan, option: nil).count == 2)
    }

    @Test func missedConnectionNeedsTheTraveler() throws {
        let japan = try Japan()
        let flight = try #require(japan.trip.journeys.first { $0.serviceNumber == "JL 112" }?.rescueJourney)
        let plan = TripRescue.plan(journey: flight, delayMinutes: 360, keep: [], trip: japan.trip.rescueTrip)
        #expect(plan.needsAttention.map(\.name) == ["ANA NH 114"])
        #expect(plan.flexible == nil)
    }

    // MARK: Preview

    @Test func previewShowsBothDays() throws {
        let japan = try Japan()
        let plan = japan.plan(180), trip = japan.trip.rescueTrip
        let days = TripRescue.previewDays(plan, option: plan.recommended)
        #expect(days.count == 2)
        let first = TripRescue.preview(plan, option: plan.recommended, day: days[0], trip: trip)
        #expect(first.map(\.number) == [nil, 1, 2, 3])
        #expect(first[0].name == "Kiyomizu-dera")
        #expect(first.last?.name == "Kikunoi Honten")
        let second = TripRescue.preview(plan, option: plan.recommended, day: days[1], trip: trip)
        #expect(second.first { $0.state == .added }?.number == 5)
        #expect(japan.temple.day == days[0], "Previewing changes nothing")
    }

    // MARK: Apply and undo

    @Test func applyMovesOneStopAndUndoRestoresEverything() throws {
        let japan = try Japan()
        let scheduled = japan.train.arrivalTime, day = japan.temple.dayKey, time = japan.temple.time
        let dinner = (japan.dinner.dayKey, japan.dinner.time)
        let plan = japan.plan(180)
        TripRescue.apply(plan, option: plan.recommended, journey: japan.train, trip: japan.trip)
        try japan.container.mainContext.save()

        #expect(japan.train.arrivalTime == scheduled, "The schedule is never overwritten")
        #expect(japan.train.delayMinutes == 180)
        #expect(japan.temple.day == plan.recommended?.day)
        #expect((japan.dinner.dayKey, japan.dinner.time) == dinner)
        let row = try #require(ItineraryBuilder.entries(for: japan.trip).first { $0.ref == .journey(japan.train.id) })
        #expect(row.statusText == "3h late")

        #expect(TripRescue.undo(journey: japan.train, trip: japan.trip))
        #expect(japan.temple.dayKey == day && japan.temple.time == time)
        #expect(japan.train.expectedArrival == nil && japan.train.rescueUndo == nil)
    }

    @Test func undoKeepsLaterEdits() throws {
        let japan = try Japan()
        let plan = japan.plan(180)
        TripRescue.apply(plan, option: plan.recommended, journey: japan.train, trip: japan.trip)
        let edited = Fixture.day("2030-01-01")
        japan.temple.day = edited
        #expect(!TripRescue.undo(journey: japan.train, trip: japan.trip))
        #expect(japan.temple.day == edited)
        #expect(japan.train.expectedArrival == nil)
    }

    @Test func skippingKeepsTheRecord() throws {
        let japan = try Japan()
        let plan = japan.plan(180)
        TripRescue.apply(plan, option: plan.options.last, journey: japan.train, trip: japan.trip)
        #expect(japan.temple.status == .skipped)
        TripRescue.undo(journey: japan.train, trip: japan.trip)
        #expect(japan.temple.status == .planned)
    }

    // MARK: Turning the model's answer into minutes

    private func timing(_ kind: String, _ hours: Int = 0, _ minutes: Int = 0, _ clock: String = "") throws -> RescueTiming {
        RescueTiming(TimingReading(evidence: "", kind: kind, hours: hours, minutes: minutes, clock: clock), journey: try Japan().rescue)
    }

    @Test func readingsBecomeMinutes() throws {
        #expect(try timing("amount of delay", 3) == .delay(minutes: 180))
        #expect(try timing("amount of delay", 1, 30) == .delay(minutes: 90))
        #expect(try timing("amount of delay", 1, 90) == .delay(minutes: 90), "\"90 min\" read as 1 h and 90 min")
        #expect(try timing("amount of delay") == .unknownLength)
        #expect(try timing("amount of delay", 40) == .unknownLength, "Longer than Atlas can plan for")
        #expect(try timing("late, no amount") == .unknownLength)
        #expect(try timing("cancelled") == .cancelled)
        #expect(try timing("nothing about lateness") == .notAboutDelay)
    }

    @Test func clockTimesBeatTheModelsArithmetic() throws {
        // 1:15 PM scheduled arrival.
        #expect(try timing("amount of delay", 3, 15, "4:15") == .delay(minutes: 180))
        #expect(try timing("clock time of arrival", 0, 0, "16:15") == .delay(minutes: 180))
        #expect(try timing("clock time of arrival", 0, 0, "5 pm") == .delay(minutes: 225))
        #expect(try timing("clock time of arrival", 0, 0, "12:30 am") == .delay(minutes: 675))
        #expect(try timing("clock time of arrival", 0, 0, "1:15 PM") == .unknownLength, "That's the scheduled time")
        #expect(try timing("clock time of arrival", 0, 0, "soon") == .unknownLength)
    }

    // MARK: Checking the model's wording

    @Test func wordingMustMatchTheFacts() throws {
        let plan = try Japan().plan(180)
        func ok(_ text: String) -> Bool { RescueWording.isFaithful(text, to: plan) }
        #expect(ok("Your train now arrives in Kyoto at 4:15 PM, so you’ll miss your 4:00 PM visit to Kiyomizu-dera. The dinner at Kikunoi Honten at 7:00 PM still works."))
        #expect(!ok("Your train now arrives at 4:15 PM. Dinner at Kikunoi Honten at 7:00 PM still works."), "Leaves out the conflict")
        #expect(!ok("Your train now arrives at 4:15 PM. Your 4:00 PM visit to Kiyomizu-dera still fits perfectly."), "Wrong")
        #expect(!ok("Your train now arrives at 4:15 PM, so you'll miss Kiyomizu-dera. You can't make Kikunoi Honten."), "Invents a conflict")
        #expect(!ok("Your train now arrives at 4:45 PM, so you'll miss Kiyomizu-dera."), "Wrong time")
        #expect(!ok(""))
        #expect(ok(TripRescue.facts(for: plan).joined(separator: " ")), "The fallback text passes too")
    }

    // MARK: The whole flow

    @Test func sentenceToPlan() async throws {
        let japan = try Japan()
        let reader = ScriptedReader(reading: .init(evidence: "three hours late", kind: "amount of delay", hours: 3, minutes: 0, clock: ""),
                                    keeps: { stops in Set(stops.indices.filter { stops[$0].contains("dinner") }) }, choiceIndex: 1,
                                    wording: "Your train arrives at 4:15 PM, so you'll miss Kiyomizu-dera.")
        let session = RescueSession(journey: japan.train, trip: japan.trip, reader: reader)
        session.message = "My train gets in three hours late. Keep dinner."
        await session.read()
        #expect(session.delayMinutes == 180)
        #expect(session.note == .understood("Nozomi 225 · 3h late · keep Kikunoi Honten"))
        session.makePlan()
        await session.finishExplaining()
        #expect(session.explanationIsGenerated)
        #expect(session.option?.kind == .nextDaySameTime)
        session.reply = "before we eat"
        await session.choose()
        #expect(session.option?.kind == .laterSameDay)
        session.apply()
        #expect(japan.clock(japan.temple.time) == "17:15")
    }

    @Test func wrongWordingIsReplacedByTheFacts() async throws {
        let japan = try Japan()
        let session = RescueSession(journey: japan.train, trip: japan.trip, reader: ScriptedReader(wording: "Everything is fine at 4:15 PM!"))
        session.delayMinutes = 180
        session.makePlan()
        await session.finishExplaining()
        #expect(!session.explanationIsGenerated)
        #expect(session.explanation.contains("Kiyomizu-dera"))
    }

    @Test func failureLeavesTheControlsInCharge() async throws {
        let japan = try Japan()
        let session = RescueSession(journey: japan.train, trip: japan.trip, reader: ScriptedReader(fails: true))
        session.message = "3 hours late"
        await session.read()
        #expect(session.delayMinutes == 0)
        if case .question = session.note {} else { Issue.record("Expected a question") }
        #expect(session.keep.contains(.dining(japan.dinner.id)), "Reservations stay protected")
    }

    @Test func worksWithoutALanguageModel() throws {
        let japan = try Japan()
        let session = RescueSession(journey: japan.train, trip: japan.trip, reader: nil)
        session.delayMinutes = 180
        session.makePlan()
        #expect(session.plan?.flexible?.name == "Kiyomizu-dera")
        #expect(session.explanation.contains("no longer fits"))
        session.apply()
        #expect(japan.train.delayMinutes == 180)
    }

    @Test func messageAboutAnotherJourneySwitchesToIt() async throws {
        let japan = try Japan()
        // Upcoming journeys in order: UA 7, Nozomi 225, Special Rapid, JL 112, NH 114.
        let reader = ScriptedReader(reading: .init(evidence: "20 minutes", kind: "amount of delay", hours: 0, minutes: 20, clock: ""), journeyIndex: 2)
        let session = RescueSession(journey: japan.train, trip: japan.trip, reader: reader)
        session.message = "The Osaka train is 20 minutes late"
        await session.read()
        #expect(session.journey.serviceNumber == "Special Rapid")
        #expect(session.delayMinutes == 20)
    }

    @Test func finishedJourneysCannotBeDelayed() throws {
        let japan = try Japan()
        #expect(japan.train.canReportDelay(today: .today()))
        japan.train.status = .completed
        #expect(!japan.train.canReportDelay(today: .today()))
    }
}

/// Uses the real on-device model, so it only runs where Apple Intelligence is ready: a supported
/// iPhone or iPad, or a Mac with the "My Mac (Designed for iPad)" destination.
@MainActor
@Suite("Trip Rescue with Apple Intelligence", .enabled(if: RescueAI.isReady), .serialized)
struct TripRescueLiveTests {
    @Test(arguments: [
        ("My train gets in three hours late. Keep dinner.", 180),
        ("We'll arrive at 4:15 instead of 1:15. Keep dinner.", 180),
        ("train delayed 90 min, don't touch the dinner reservation", 90),
        ("Half an hour late", 30),
        ("Mi tren llega tres horas tarde. Mantén la cena.", 180),
    ])
    func understandsDelays(message: String, minutes: Int) async throws {
        let japan = try Japan()
        let session = RescueSession(journey: japan.train, trip: japan.trip, reader: OnDeviceRescueReader())
        session.message = message
        await session.read()
        #expect(session.delayMinutes == minutes)
        #expect(session.keep.contains(.dining(japan.dinner.id)))
    }

    @Test(arguments: ["My train is late.", "My train is cancelled.", "What's the weather in Kyoto?"])
    func asksInsteadOfGuessing(message: String) async throws {
        let japan = try Japan()
        let session = RescueSession(journey: japan.train, trip: japan.trip, reader: OnDeviceRescueReader())
        session.message = message
        await session.read()
        #expect(session.delayMinutes == 0)
        if case .question = session.note {} else { Issue.record("Expected a question") }
    }

    @Test func explainsAndUnderstandsTheReply() async throws {
        let japan = try Japan()
        let session = RescueSession(journey: japan.train, trip: japan.trip, reader: OnDeviceRescueReader())
        session.delayMinutes = 180
        session.makePlan()
        await session.finishExplaining()
        #expect(session.explanationIsGenerated, "The wording should pass the fact check")
        session.reply = "same day, before dinner"
        await session.choose()
        #expect(session.option?.kind == .laterSameDay)
    }
}
