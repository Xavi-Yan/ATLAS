import Foundation
import SwiftData
import Testing
@testable import Atlas

@MainActor
@Suite("Show This to Staff")
struct StaffCardTests {
    private let book = StaffPhrasebook.shared

    private func card(_ journey: Journey, _ side: StaffSide = .departing, _ request: String = "elevator") throws -> StaffCard {
        try #require(StaffCard.make(for: journey, side: side, requestID: request))
    }

    private func journey(_ mode: TravelMode, in context: ModelContext, to other: String = "FR") -> Journey {
        let zone = "Europe/Paris"
        let a = Fixture.place("Alpha", kind: .station, city: "Alpha", cc: other, tz: zone, in: context)
        let b = Fixture.place("Beta", kind: .station, city: "Beta", cc: other, tz: zone, in: context)
        let trip = Fixture.trip("T", "2027-06-01", "2027-06-05", in: context)
        return Fixture.journey(trip, mode, from: a, to: b, depart: ("2027-06-02", 9, 0), arrive: ("2027-06-02", 11, 0), status: .booked, in: context)
    }

    // MARK: The phrasebook

    @Test func everyRequestIsWrittenInEveryLanguageForEveryMode() {
        #expect(book.requests.count >= 8)
        #expect(Set(book.requests.map(\.id)).count == book.requests.count)
        for request in book.requests {
            let english = Set(request.text["en", default: [:]].keys)
            for language in book.languages {
                #expect(Set(request.text[language.code, default: [:]].keys) == english, "\(request.id) \(language.code)")
                for mode in TravelMode.allCases {
                    for side in StaffSide.allCases {
                        #expect(request.text(in: language.code, mode: mode, side: side)?.isEmpty == false, "\(request.id) \(language.code)")
                    }
                }
            }
        }
    }

    @Test func japanesePhrasesAreJapanese() {
        for request in book.requests {
            for text in request.text["ja", default: [:]].values {
                #expect(text.contains(/\p{Hiragana}/) && !text.contains(/[A-Za-z]/), "\(text)")
                // Each phrase stays on one line, so none may be too long for a narrow phone.
                #expect(text.split(separator: "|").allSatisfy { $0.count <= 8 }, "\(text)")
            }
        }
    }

    @Test func everyJapaneseStationAndAirportHasItsLocalName() {
        let kinds: Set<PlaceKind> = [.station, .airport, .busStation, .port, .city]
        let places = PlaceCatalog.shared.entries.filter { $0.countryCode == "JP" && kinds.contains($0.placeKind) }
        #expect(places.count > 20)
        for place in places { #expect(place.localName?.isEmpty == false, "\(place.name)") }
    }

    // MARK: The card

    @Test func kyotoTrainFromTokyo() throws {
        let japan = try Japan()
        let card = try card(japan.train)
        #expect(card.languageCode == "ja")
        #expect(card.place == .init(english: "Tokyo Station", local: "東京駅"))
        #expect(card.journey == .init(english: "Nozomi 225 to Kyoto Station", local: "のぞみ225号 → 京都駅"))
        #expect(card.time?.local?.hasSuffix(") 11:00発") == true)
        #expect(card.time?.english.hasPrefix("Departs Sun") == true)
        #expect(card.request.english == "Could you point me to the elevator?")
        #expect(card.request.local == "エレベーターの場所を教えていただけますか。")
        #expect(card.request.localPhrases.joined() == card.request.local)
        #expect(card.englishOnlyReason == nil)
    }

    @Test func arrivingShowsTheOtherStationAndAReportedDelay() throws {
        let japan = try Japan()
        japan.train.expectedArrival = japan.train.arrivalTime?.addingTimeInterval(3 * 3600)
        let card = try card(japan.train, .arriving)
        #expect(card.place.local == "京都駅")
        #expect(card.time?.local?.hasSuffix("16:15着") == true)
    }

    @Test func privateDetailsNeverAppear() throws {
        let japan = try Japan()
        for journey in japan.trip.journeys {
            journey.bookingReference = "SECRETREF"; journey.notes = "SECRETNOTE"; journey.seat = "SECRETSEAT"
            for side in StaffSide.allCases {
                for request in book.requests {
                    #expect(!"\(try card(journey, side, request.id))".contains("SECRET"))
                }
            }
        }
    }

    @Test func questionsFollowTheModeAndTheEndOfTheJourney() throws {
        let japan = try Japan()
        let flight = try #require(japan.trip.journeys.first { $0.serviceNumber == "JL 112" })
        #expect(try card(flight, .departing, "platform").request.local == "この便の搭乗口はどこですか。")
        #expect(try card(flight).journey?.local == "JL 112 → 羽田空港")
        #expect(try card(japan.train, .arriving, "wheelchair").request.english.contains("exit"))
        // A platform question makes no sense after arriving, so the card falls back to the first request.
        #expect(try card(japan.train, .arriving, "platform").request.english.contains("elevator"))
        #expect(try card(japan.train, .departing, "unknown").request.english.contains("elevator"))
    }

    @Test func languageFollowsTheCountryOfTheStationShown() throws {
        let japan = try Japan()
        let home = try #require(japan.trip.journeys.first { $0.serviceNumber == "NH 114" })
        #expect(try card(home).languageCode == "ja")
        // Nothing local to add for Houston, so the line appears once, in English.
        #expect(try card(home).journey == .init(english: "NH 114 to George Bush Intercontinental", local: nil))
        let houston = try card(home, .arriving)
        #expect(houston.languageCode == nil && houston.request.local == nil && houston.place.local == nil)
        #expect(houston.englishOnlyReason == nil, "English is the local language there")
    }

    @Test func otherCountriesSayTheCardIsOnlyInEnglish() throws {
        let context = ModelContext(try Fixture.container())
        let card = try card(journey(.train, in: context))
        #expect(card.languageCode == nil)
        #expect(card.englishOnlyReason?.contains("English only") == true)
    }

    @Test func missingDetailsAreLeftOutAndTypedNamesKept() throws {
        let context = ModelContext(try Fixture.container())
        let j = journey(.ferry, in: context, to: "JP")
        j.departureTime = nil; j.arrivalTime = nil
        let card = try card(j)
        #expect(card.place == .init(english: "Alpha", local: nil))
        #expect(card.journey == .init(english: "Ferry to Beta", local: nil))
        #expect(card.time == .init(english: "Departs Wed, Jun 2", local: "6月2日(水)発"))
        #expect(card.request.local != nil)
        #expect(try self.card(j, .arriving).time == nil)
        j.origin = nil
        #expect(StaffCard.make(for: j, side: .departing, requestID: "elevator") == nil)
        #expect(j.staffSide() == .arriving)
    }

    @Test func aRenamedStationShowsWhatTheTravelerTyped() throws {
        let japan = try Japan()
        japan.train.origin?.name = "Meeting point"
        #expect(try card(japan.train).place == .init(english: "Meeting point", local: nil))
    }

    // MARK: When it is offered

    @Test func offeredOnlyForJourneysStillAheadWithStaff() throws {
        let context = ModelContext(try Fixture.container())
        let train = journey(.train, in: context)
        #expect(train.canShowToStaff(today: Fixture.day("2027-06-01")))
        #expect(train.canShowToStaff(today: Fixture.day("2027-06-02")))
        #expect(!train.canShowToStaff(today: Fixture.day("2027-06-03")))
        train.status = .cancelled
        #expect(!train.canShowToStaff(today: Fixture.day("2027-06-01")))
        train.status = .completed
        #expect(!train.canShowToStaff(today: Fixture.day("2027-06-01")))
        #expect(!journey(.drive, in: context).canShowToStaff(today: Fixture.day("2027-06-01")))
    }

    @Test func switchesToArrivingAfterDeparture() throws {
        let context = ModelContext(try Fixture.container())
        let train = journey(.train, in: context)
        let departure = try #require(train.departureTime)
        #expect(train.staffSide(now: departure.addingTimeInterval(-60)) == .departing)
        #expect(train.staffSide(now: departure.addingTimeInterval(60)) == .arriving)
    }
}
