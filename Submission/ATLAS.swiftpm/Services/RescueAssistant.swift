import Foundation
import FoundationModels

// Apple Intelligence's part in Trip Rescue.
//
// Each request asks the on-device model one small question. Testing showed that one big form
// for everything, or letting the model call tools and plan by itself, was unreliable: the model
// is good with words and poor at arithmetic. So it reads and writes, and TripRescue calculates.
// See ARCHITECTURE.md for the measurements.

/// What the traveler's message says about timing.
enum RescueTiming: Equatable {
    case delay(minutes: Int)
    /// Late, but with no usable length or arrival time: ask with the delay controls.
    case unknownLength
    case cancelled
    case notAboutDelay
}

/// The questions Trip Rescue asks a language model. Tests replace this with a scripted reader.
nonisolated protocol RescueReader: Sendable {
    func timing(of message: String) async throws -> TimingReading
    /// Index of the journey the message is about, or nil for the one already open.
    func journey(in message: String, opened: String, all: [String]) async throws -> Int?
    /// Indexes of the plans the message asks to keep.
    func keptStops(in message: String, stops: [String]) async throws -> Set<Int>
    /// Index of the option a reply picks, or nil when it isn't clear.
    func choice(in reply: String, stop: String, options: [String]) async throws -> Int?
    func explain(facts: [String]) async throws -> String
}

/// The model copies what was said. Swift turns it into minutes (see `RescueTiming.init`).
@Generable
nonisolated struct TimingReading: Equatable, Sendable {
    @Guide(description: "The exact words that say how late, how long, or when they arrive. Empty if there are none.")
    var evidence: String
    @Guide(description: "Which of these the words describe", .anyOf(["amount of delay", "clock time of arrival", "cancelled", "late, no amount", "nothing about lateness"]))
    var kind: String
    @Guide(description: "Hours written in the amount of delay, else 0")
    var hours: Int
    @Guide(description: "Minutes written in the amount of delay, else 0")
    var minutes: Int
    @Guide(description: "Arrival clock time as written, else empty")
    var clock: String
}

extension RescueTiming {
    init(_ reading: TimingReading, journey: RescueJourney) {
        // A clock time the model copied is more reliable than any arithmetic it did.
        if reading.kind != "nothing about lateness", reading.kind != "cancelled" || reading.hours + reading.minutes == 0,
           let clock = ClockText.first(in: reading.clock) {
            self = Self.delay(arrivingAt: clock, journey: journey).map { .delay(minutes: $0) } ?? .unknownLength
            return
        }
        switch reading.kind {
        case "cancelled": self = .cancelled
        case "nothing about lateness": self = .notAboutDelay
        default:
            // "90 min" sometimes comes back as 1 hour and 90 minutes.
            let total = reading.minutes >= 60 ? reading.minutes : reading.hours * 60 + reading.minutes
            self = (1...TripRescue.maxDelayMinutes).contains(total) ? .delay(minutes: total) : .unknownLength
        }
    }

    /// Minutes from the scheduled arrival to the next time the clock shows `clock`.
    static func delay(arrivingAt clock: ClockText, journey: RescueJourney) -> Int? {
        let possible = clock.minutesOfDay.flatMap { minutes in
            [0, 1].map { journey.arrivalDay.adding(days: $0).date(hour: minutes / 60, minute: minutes % 60, in: journey.timeZone) }
        }
        return possible.map { Int((($0.timeIntervalSince(journey.scheduledArrival)) / 60).rounded()) }
            .filter { (1...TripRescue.maxDelayMinutes).contains($0) }.min()
    }
}

/// A clock time in free text: "4:15 PM", "16:15", "5 pm".
struct ClockText: Hashable {
    /// One value when AM/PM or a 24-hour time makes it certain, else both halves of the day.
    let minutesOfDay: [Int]

    static func all(in text: String) -> [ClockText] {
        text.replacing(/[\u{202F}\u{00A0}]/, with: " ").matches(of: /(\d{1,2})(?:[:.](\d{2}))?\s*([AaPp])?\.?([Mm])?\b/).compactMap { m in
            guard let hour = Int(m.1), hour < 24, m.2 != nil || (m.3 != nil && m.4 != nil) else { return nil }
            let minute = m.2.flatMap { Int($0) } ?? 0
            guard minute < 60 else { return nil }
            if let half = m.3, m.4 != nil, hour <= 12 {
                return ClockText(minutesOfDay: [(hour % 12 + (half.lowercased() == "p" ? 12 : 0)) * 60 + minute])
            }
            return ClockText(minutesOfDay: (1...12).contains(hour) ? [hour % 12 * 60 + minute, (hour % 12 + 12) * 60 + minute] : [hour * 60 + minute])
        }
    }

    static func first(in text: String) -> ClockText? { all(in: text).first }
}

/// Whether Apple Intelligence can be used right now, in words for the traveler.
enum RescueAI {
    nonisolated static var isReady: Bool { SystemLanguageModel.default.isAvailable }

    static var unavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available: nil
        case .unavailable(.appleIntelligenceNotEnabled): "Turn on Apple Intelligence in Settings to describe the change in your own words."
        case .unavailable(.modelNotReady): "Apple Intelligence is still getting ready on this device."
        case .unavailable: "This device doesn't support Apple Intelligence."
        }
    }
}

/// The on-device model. Nothing leaves the device and no network is used.
nonisolated struct OnDeviceRescueReader: RescueReader {
    private let exact = GenerationOptions(samplingMode: .greedy)

    /// Loads the model early, so the first answer is faster.
    static func prewarm() {
        if SystemLanguageModel.default.isAvailable { LanguageModelSession().prewarm() }
    }

    func timing(of message: String) async throws -> TimingReading {
        try await LanguageModelSession(instructions: """
        Read a traveler's message and report what it says about a late or cancelled journey. Never guess and never calculate.
        Examples:
        "Bus is two and a half hours late" -> evidence "two and a half hours late", kind "amount of delay", hours 2, minutes 30, clock ""
        "Ferry is 75 min behind, save lunch" -> evidence "75 min behind", kind "amount of delay", hours 0, minutes 75, clock ""
        "We land at 9:40 pm now" -> evidence "land at 9:40 pm", kind "clock time of arrival", hours 0, minutes 0, clock "9:40 pm"
        "Not there until 8 in the evening" -> evidence "until 8 in the evening", kind "clock time of arrival", hours 0, minutes 0, clock "8 pm"
        "The bus isn't running" -> evidence "isn't running", kind "cancelled", hours 0, minutes 0, clock ""
        "Ferry is late, no idea how long" -> evidence "late", kind "late, no amount", hours 0, minutes 0, clock ""
        "Where can I buy a hat?" -> evidence "", kind "nothing about lateness", hours 0, minutes 0, clock ""
        """).respond(to: "Message: \"\(message)\"", generating: TimingReading.self, options: exact).content
    }

    func journey(in message: String, opened: String, all: [String]) async throws -> Int? {
        guard all.count > 1 else { return nil }
        let none = "no other journey named"
        let answer = try await pick("journey", "The journey the message is about", from: all + [none], prompt: "Message: \"\(message)\"", instructions: """
        A traveler has opened this journey: \(opened). Decide which journey their message is about. "My train", "the train", "we" and similar mean the opened journey.
        Choose another journey only if they name its type, number or destination. Journeys: \(all.joined(separator: "; "))
        """)
        return all.firstIndex(of: answer)
    }

    func keptStops(in message: String, stops: [String]) async throws -> Set<Int> {
        guard !stops.isEmpty else { return [] }
        // One verdict per plan. Asked for a list instead, the model tends to return every plan.
        let keep = "must keep"
        let root = DynamicGenerationSchema(name: "Stops", properties: stops.enumerated().map { i, stop in
            .init(name: "stop\(i + 1)", description: stop,
                  schema: .init(name: "Verdict\(i + 1)", anyOf: [keep, "can move or skip", "not mentioned"]))
        })
        let content = try await LanguageModelSession(instructions: """
        Read a traveler's message. For each planned stop say whether the message asks to keep it. Most stops are "not mentioned".
        Planned stops: \(stops.enumerated().map { "stop\($0 + 1) = \($1)" }.joined(separator: "; "))
        Example with stops museum, lunch, hotel: "Bus late, save lunch" -> museum "not mentioned", lunch "must keep", hotel "not mentioned"
        """).respond(to: "Message: \"\(message)\"", schema: GenerationSchema(root: root, dependencies: []), options: exact).content
        return try Set(stops.indices.filter { try content.value(String.self, forProperty: "stop\($0 + 1)") == keep })
    }

    func choice(in reply: String, stop: String, options: [String]) async throws -> Int? {
        let answer = try await pick("choice", "The option the traveler wants", from: options + ["unclear"], prompt: "Reply: \"\(reply)\"", instructions: """
        \(stop) no longer fits. The traveler was offered these options: \(options.joined(separator: "; ")). Decide which one their reply picks. \
        A reply that gives no time, or an unsure reply, or a time that isn't offered, is "unclear".
        Examples with other options: "tonight then" -> the same-day option. "tomorrow, no rush" -> the open next-day option. "forget it" -> the skip option. "maybe Friday" -> unclear.
        """)
        return options.firstIndex(of: answer)
    }

    func explain(facts: [String]) async throws -> String {
        try await LanguageModelSession(instructions: """
        You are a calm travel companion. Rewrite the facts as two or three short, natural sentences to the traveler ("you"). \
        Mention every plan in the facts and keep its time. Add nothing: no advice, no other times, no claims that anything was booked, contacted or confirmed.
        Example facts:
        The bus now arrives in Porto at 6:20 PM instead of 4:20 PM.
        The 5:00 PM visit at Clerigos Tower starts before the arrival, so it no longer fits.
        The 8:30 PM dinner at Casa Guedes still fits.
        Example answer:
        Your bus now reaches Porto at 6:20 PM, so you'll miss your 5:00 PM visit to Clerigos Tower. The good news: dinner at Casa Guedes at 8:30 PM still works.
        Example facts:
        The ferry now arrives in Split at 2:10 PM instead of 1:30 PM.
        The 4:00 PM visit at Marjan Hill still fits.
        Example answer:
        Your ferry now reaches Split at 2:10 PM instead of 1:30 PM. Your 4:00 PM visit to Marjan Hill still fits.
        """).respond(to: "Facts:\n\(facts.joined(separator: "\n"))", options: exact).content
    }

    /// Guided generation limited to the given answers, so the model can't invent a record.
    private func pick(_ name: String, _ description: String, from choices: [String], prompt: String, instructions: String) async throws -> String {
        let root = DynamicGenerationSchema(name: "Answer", properties: [
            .init(name: name, description: description, schema: .init(name: "Choice", anyOf: choices)),
        ])
        return try await LanguageModelSession(instructions: instructions)
            .respond(to: prompt, schema: GenerationSchema(root: root, dependencies: []), options: exact)
            .content.value(forProperty: name)
    }
}

/// Checks the model's wording against the facts before anyone sees it.
enum RescueWording {
    static func isFaithful(_ text: String, to plan: RescuePlan) -> Bool {
        let allowed = Set(TripRescue.facts(for: plan).flatMap { ClockText.all(in: $0) }.flatMap(\.minutesOfDay))
        let used = ClockText.all(in: text)
        guard !text.isEmpty, text.count < 600, used.allSatisfy({ !allowed.isDisjoint(with: $0.minutesOfDay) }) else { return false }
        let (h, m) = TimeMath.hourMinute(of: plan.newArrival, in: plan.journey.timeZone)
        guard used.contains(where: { $0.minutesOfDay.contains(h * 60 + m) }) else { return false }
        return plan.findings.allSatisfy { agrees(text, with: $0, plan: plan) }
    }

    /// Conflicts must be mentioned as conflicts, and plans that fit must not sound like one.
    private static func agrees(_ text: String, with finding: RescueFinding, plan: RescuePlan) -> Bool {
        func key(_ stop: RescueStop) -> Substring { stop.name.split(separator: " ").first { $0.count > 2 } ?? "" }
        let missed = plan.findings.filter { $0.effect == .missed }.map { key($0.stop) }
        let clauses = text.split(separator: /[.!?;]\s+|\n+|\bbut\b|\bwhile\b|\bthough\b/)
        let about = clauses.filter { $0.localizedCaseInsensitiveContains(key(finding.stop)) }
        func isBad(_ clause: Substring) -> Bool {
            clause.contains(/(?i)\b(miss|missed|no longer|not|can't|cannot|won't|isn't|doesn't|conflicts?|clash(es)?|too late|unable|before you (arrive|get)|before (the|your) arrival)\b/)
        }
        switch finding.effect {
        case .missed: return !about.isEmpty && about.allSatisfy(isBad)
        case .tight: return !about.isEmpty && !text.localizedCaseInsensitiveContains("perfect")
        case .fits:
            // "You'll miss A; B still fits" in one clause is fine, B alone sounding bad isn't.
            return about.allSatisfy { clause in !isBad(clause) || missed.contains { clause.localizedCaseInsensitiveContains($0) } }
        case .lateCheckIn: return true
        }
    }
}
