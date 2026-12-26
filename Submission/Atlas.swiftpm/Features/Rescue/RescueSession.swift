import Foundation
import Observation

/// State of one "Plans Changed" sheet. Apple Intelligence and the manual controls fill in the
/// same values, so the whole flow works without a language model.
@Observable
final class RescueSession {
    enum Note: Equatable { case understood(String), question(String) }

    let trip: Trip
    private(set) var journey: Journey
    private let reader: (any RescueReader)?

    var message = ""
    var delayMinutes = 0
    var keep: Set<ItineraryRef> = []
    private(set) var isReading = false
    private(set) var note: Note?

    private(set) var plan: RescuePlan?
    private(set) var snapshot: RescueTrip
    var option: RescueOption?
    private(set) var explanation = ""
    private(set) var explanationIsGenerated = false
    var reply = ""
    private(set) var isChoosing = false
    private(set) var replyNote: String?
    private var explaining: Task<Void, Never>?

    init(journey: Journey, trip: Trip, reader: (any RescueReader)?) {
        self.journey = journey
        self.trip = trip
        self.reader = reader
        snapshot = trip.rescueTrip
        open(journey)
    }

    var usesAppleIntelligence: Bool { reader != nil }

    /// Plans after the scheduled arrival.
    var stops: [RescueStop] {
        guard let j = journey.rescueJourney else { return [] }
        return TripRescue.stopsAfterArrival(j, in: snapshot).filter { $0.kind != .departure }
    }

    /// The ones Atlas could move, offered as "keep" switches.
    var choosableStops: [RescueStop] { stops.filter(\.isMovable) }

    var newArrival: Date? { journey.arrivalTime?.addingTimeInterval(TimeInterval(delayMinutes * 60)) }

    private func open(_ journey: Journey) {
        self.journey = journey
        delayMinutes = max(0, journey.delayMinutes)
        // Reservations start protected: Atlas can't change a booking.
        keep = Set(stops.filter(\.hasReservation).map(\.ref))
    }

    // MARK: Reading the message

    func read() async {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let reader, !text.isEmpty, !isReading, let opened = journey.rescueJourney else { return }
        isReading = true
        note = nil
        defer { isReading = false }
        let candidates = trip.journeys.filter { $0.canReportDelay(today: .today()) && $0.arrivalTime != nil }
            .sorted { $0.arrivalTime! < $1.arrivalTime! }
        let journeyNames = candidates.compactMap { $0.rescueJourney?.spokenName }
        let stopNames = stops.map(\.spokenName)
        do {
            // Three small questions, asked together.
            async let timing = reader.timing(of: text)
            async let which = reader.journey(in: text, opened: opened.spokenName, all: journeyNames)
            async let kept = reader.keptStops(in: text, stops: stopNames)
            var (reading, index, keptIndexes) = try await (timing, which, kept)

            var target = opened
            if let index, candidates[index].id != journey.id, let other = candidates[index].rescueJourney {
                open(candidates[index])
                target = other
                keptIndexes = try await reader.keptStops(in: text, stops: stops.map(\.spokenName))
            }
            let current = stops
            let asked = Set(keptIndexes.map { current[$0].ref })
            keep = Set(current.filter(\.hasReservation).map(\.ref)).union(asked)

            switch RescueTiming(reading, journey: target) {
            case .delay(let minutes):
                delayMinutes = minutes
                let names = current.filter { asked.contains($0.ref) }.map(\.name)
                note = .understood(([target.title, "\(Format.duration(TimeInterval(minutes * 60))) late"]
                                    + (names.isEmpty ? [] : ["keep \(names.formatted(.list(type: .and)))"])).joined(separator: " · "))
            case .unknownLength:
                note = .question("How late is it? Set the delay below.")
            case .cancelled:
                note = .question("That sounds like a cancellation. Atlas can't find you another \(target.mode.title.lowercased()). Once you know your new arrival, set the delay below.")
            case .notAboutDelay:
                note = .question("I didn't find a delay in that. Try “3 hours late. Keep dinner.” or set it below.")
            }
        } catch {
            note = .question("Apple Intelligence couldn't read that one. Set the delay below.")
        }
    }

    // MARK: The new plan

    func makePlan() {
        guard let rescueJourney = journey.rescueJourney, delayMinutes > 0 else { return }
        let plan = TripRescue.plan(journey: rescueJourney, delayMinutes: delayMinutes, keep: keep, trip: snapshot)
        self.plan = plan
        option = plan.recommended
        reply = ""
        replyNote = nil
        explanation = TripRescue.facts(for: plan).joined(separator: " ")
        explanationIsGenerated = false
        explaining?.cancel()
        guard let reader else { return }
        explaining = Task {
            guard let text = try? await reader.explain(facts: TripRescue.facts(for: plan, includingCheckIn: false)), !Task.isCancelled,
                  RescueWording.isFaithful(text, to: plan) else { return }
            explanation = text.trimmingCharacters(in: .whitespacesAndNewlines)
            explanationIsGenerated = true
        }
    }

    /// Waits for the model's wording (used by tests).
    func finishExplaining() async { await explaining?.value }

    func choose() async {
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let reader, let plan, let stop = plan.flexible, !text.isEmpty, !isChoosing else { return }
        isChoosing = true
        replyNote = nil
        defer { isChoosing = false }
        if let index = try? await reader.choice(in: text, stop: stop.spokenName, options: plan.options.map { $0.spokenName(for: plan) }) {
            option = plan.options[index]
            replyNote = "Selected: \(plan.options[index].title)"
        } else {
            replyNote = "I'm not sure which one you mean. Tap the one you want."
        }
    }

    func apply() {
        guard let plan else { return }
        TripRescue.apply(plan, option: option, journey: journey, trip: trip)
    }
}
