import Foundation

/// Finds dates, times and nights in a pasted booking. Exact Swift: the language model only says
/// what each one means, so it can never invent a date.
nonisolated struct BookingText: Sendable {
    struct FoundDate: Hashable, Sendable {
        let line: Int
        /// As written, for showing and for marking the line.
        let text: String
        /// The same line with this date in [[ ]], for the language model.
        let marked: String
        /// Two values when the day and month can't be told apart, day-first then month-first.
        let readings: [DayKey]
        let yearWasWritten: Bool
        var isAmbiguous: Bool { readings.count > 1 }
    }

    /// Long messages are cut here. Bookings put the facts well before this.
    static let maxLines = 200
    static let maxDates = 12
    static let maxTimeLines = 12

    let lines: [String]
    let dates: [FoundDate]

    /// `tripStart` supplies the year when the message leaves it out.
    init(_ text: String, tripStart: DayKey) {
        lines = text.split(whereSeparator: \.isNewline).flatMap { Self.sentences(String($0)) }
            .prefix(Self.maxLines).map { String($0.prefix(400)) }
        let found = lines.enumerated().flatMap { Self.dates(in: $1, line: $0, tripStart: tripStart) }
        // One date such as 25/05/2027 settles the order for the whole message.
        let numeric = lines.flatMap { $0.matches(of: Self.numericDate).compactMap { m in Int(m.1).flatMap { a in Int(m.2).map { (a, $0) } } } }
        let dayFirst = numeric.contains { $0.0 > 12 && $0.1 <= 12 }, monthFirst = numeric.contains { $0.1 > 12 && $0.0 <= 12 }
        dates = Array(found.map { date in
            guard date.isAmbiguous, dayFirst != monthFirst else { return date }
            return FoundDate(line: date.line, text: date.text, marked: date.marked, readings: [date.readings[dayFirst ? 0 : 1]], yearWasWritten: date.yearWasWritten)
        }.prefix(Self.maxDates))
    }

    /// A paragraph holds many facts, so each sentence counts as its own line.
    private static func sentences(_ line: String) -> [String] {
        // Not after "p.m." or "St.": the word before the full stop needs three letters, a digit or a bracket.
        line.replacing(/([\p{L}]{3}|[\d)]|\d\s?[ap]m)([.!?])\s+(?=\p{Lu})/) { "\($0.1)\($0.2)\n" }
            .split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    // MARK: Dates

    nonisolated(unsafe) private static let numericDate = /\b(\d{1,2})[\/.](\d{1,2})[\/.](\d{4}|\d{2})\b/
    private static let months = ["jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6, "jul": 7, "aug": 8, "sep": 9, "oct": 10, "nov": 11, "dec": 12]

    private static func dates(in line: String, line index: Int, tripStart: DayKey) -> [FoundDate] {
        var found: [(range: Range<String.Index>, readings: [DayKey], hasYear: Bool)] = []
        func add(_ range: Range<String.Index>, _ parts: [(y: Int?, m: Int, d: Int)]) {
            guard !found.contains(where: { $0.range.overlaps(range) }) else { return }
            let days = parts.compactMap { p in valid(year: p.y ?? year(month: p.m, day: p.d, near: tripStart), month: p.m, day: p.d) }
            guard !days.isEmpty else { return }
            found.append((range, days.count == 2 && days[0] == days[1] ? [days[0]] : days, parts[0].y != nil))
        }
        func number(_ s: Substring?) -> Int? { s.flatMap { Int($0) } }
        func month(_ s: Substring) -> Int { months[s.prefix(3).lowercased()] ?? 0 }

        for m in line.matches(of: /(\d{4})年(\d{1,2})月(\d{1,2})日/) { add(m.range, [(number(m.1), number(m.2)!, number(m.3)!)]) }
        for m in line.matches(of: /(\d{1,2})月(\d{1,2})日/) { add(m.range, [(nil, number(m.1)!, number(m.2)!)]) }
        for m in line.matches(of: /\b(\d{4})[-\/.](\d{1,2})[-\/.](\d{1,2})\b/) { add(m.range, [(number(m.1), number(m.2)!, number(m.3)!)]) }
        // Ranges that write the month once: "21–24 May 2027", "May 21 - 24, 2027".
        for m in line.matches(of: /(?i)\b(\d{1,2})(?:st|nd|rd|th)?\s*(?:-|–|—|to)\s*(\d{1,2})(?:st|nd|rd|th)?\s+(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\b\.?,?(?:\s+(\d{4}))?\b/) {
            let y = number(m.4)
            add(m.1.startIndex..<m.1.endIndex, [(y, month(m.3), number(m.1)!)])
            add(m.2.startIndex..<m.range.upperBound, [(y, month(m.3), number(m.2)!)])
        }
        for m in line.matches(of: /(?i)\b(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\b\.?\s+(\d{1,2})(?:st|nd|rd|th)?\s*(?:-|–|—|to)\s*(\d{1,2})(?:st|nd|rd|th)?\b(?!:)(?:,?\s+(\d{4}))?/) {
            let y = number(m.4)
            add(m.range.lowerBound..<m.2.endIndex, [(y, month(m.1), number(m.2)!)])
            add(m.3.startIndex..<m.range.upperBound, [(y, month(m.1), number(m.3)!)])
        }
        for m in line.matches(of: /(?i)\b(\d{1,2})(?:st|nd|rd|th)?(?:\s+of)?[\s-]+(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\b\.?(?:,?[\s-]+(\d{4})\b)?/) {
            add(m.range, [(number(m.3), month(m.2), number(m.1)!)])
        }
        for m in line.matches(of: /(?i)\b(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\b\.?\s+(\d{1,2})(?:st|nd|rd|th)?\b(?!:)(?:,?\s+(\d{4})\b)?/) {
            add(m.range, [(number(m.3), month(m.1), number(m.2)!)])
        }
        // "23MAY27"
        for m in line.matches(of: /(?i)\b(\d{1,2})(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)(\d{4}|\d{2})\b/) {
            add(m.range, [(number(m.3).map { $0 < 100 ? 2000 + $0 : $0 }, month(m.2), number(m.1)!)])
        }
        for m in line.matches(of: numericDate) {
            let a = number(m.1)!, b = number(m.2)!, y = number(m.3).map { $0 < 100 ? 2000 + $0 : $0 }
            add(m.range, [(y, b, a), (y, a, b)])
        }
        // A year written once at the end of a line covers the dates before it.
        let written = Set(found.filter(\.hasYear).flatMap(\.readings).map(\.year))
        return found.sorted { $0.range.lowerBound < $1.range.lowerBound }.map { f in
            var marked = line
            marked.replaceSubrange(f.range, with: "[[\(line[f.range])]]")
            let days = !f.hasYear && written.count == 1 ? f.readings.compactMap { valid(year: written.first!, month: $0.month, day: $0.day) } : f.readings
            return FoundDate(line: index, text: String(line[f.range]).trimmingCharacters(in: .whitespaces), marked: marked, readings: days,
                             yearWasWritten: f.hasYear || written.count == 1)
        }
    }

    private static func valid(year: Int, month: Int, day: Int) -> DayKey? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        let key = DayKey(year: year, month: month, day: day)
        // "31 June" would silently become July 1.
        return key.adding(days: 0) == key ? key : nil
    }

    /// The year that puts the date closest to the trip.
    private static func year(month: Int, day: Int, near start: DayKey) -> Int {
        (start.year - 1...start.year + 1).min {
            abs(start.days(to: DayKey(year: $0, month: month, day: min(day, 28)))) < abs(start.days(to: DayKey(year: $1, month: month, day: min(day, 28))))
        } ?? start.year
    }

    // MARK: Times

    /// Sentences that mention a clock time, which is where arrival rules are. A time on its own
    /// says nothing, and lines with a date are covered by what the date means.
    var timeLines: [Int] {
        let dated = Set(dates.map(\.line))
        return Array(lines.indices.filter { i in
            !dated.contains(i) && !Self.times(in: lines[i]).isEmpty
                && lines[i].replacing(/(?i)\b[ap]\.?m\b\.?|midnight|noon/, with: "").contains(where: \.isLetter)
        }.prefix(Self.maxTimeLines))
    }

    /// Whether two dates are written as one range: "21 May 2027 – 24 May 2027", "25–28 May".
    func isRange(_ first: FoundDate, _ second: FoundDate) -> Bool {
        guard first.line == second.line, let a = first.marked.range(of: "]]"), let b = second.marked.range(of: "[[") else { return false }
        let line = lines[first.line]
        let start = first.marked.distance(from: first.marked.startIndex, to: a.lowerBound) - 2
        let end = second.marked.distance(from: second.marked.startIndex, to: b.lowerBound)
        guard start <= end, end <= line.count else { return false }
        return line.dropFirst(start).prefix(end - start).wholeMatch(of: /(?i)[\s(),a-z]{0,12}?(?:-|–|—|~|〜|～|→|\bto\b|\buntil\b|\btill\b|\bthrough\b)[\s,a-z]{0,12}/) != nil
    }

    /// Minutes after midnight, in order. Several values for one time when AM or PM isn't certain.
    static func times(in line: String) -> [[Int]] {
        var text = line
        // Dates can look like times ("22.05").
        for pattern in [numericDate] { text.replace(pattern, with: " ") }
        text.replace(/(午前|午後)?\s*(\d{1,2})時(?:(\d{1,2})分|(半))?/) { m in
            let hour = (Int(m.2) ?? 0) + (m.1 == "午後" && (Int(m.2) ?? 0) < 12 ? 12 : 0)
            return String(format: " %02d:%02d ", hour, m.4 != nil ? 30 : m.3.flatMap { Int($0) } ?? 0)
        }
        text.replace(/(?i)\bmidnight\b/, with: " 24:00 ")
        text.replace(/(?i)\b(noon|midday)\b/, with: " 12:00pm ")
        return text.replacing(/[\u{202F}\u{00A0}]/, with: " ").matches(of: /(?i)\b(\d{1,2})(?:[:.](\d{2}))?\s*(?:([ap])\.?\s?m\b\.?|h\b)?/).compactMap { m in
            guard let hour = Int(m.1), hour <= 24 else { return nil }
            let minute = m.2.flatMap { Int($0) } ?? 0
            let hasSuffix = m.0.contains(/(?i)[a-z]/)
            guard minute < 60, m.2 != nil || hasSuffix else { return nil }
            if let half = m.3?.lowercased(), (1...12).contains(hour) { return [(hour % 12 + (half == "p" ? 12 : 0)) * 60 + minute] }
            // "3:00" could be either; "03:00", "15:00" and "0:30" are certain.
            if m.3 == nil, (1...12).contains(hour), !m.1.hasPrefix("0"), !hasSuffix { return [hour % 12 * 60 + minute, (hour % 12 + 12) * 60 + minute] }
            return [hour * 60 + minute]
        }
    }

    // MARK: Nights

    /// "3 nights", "three nights", "4泊", and the line it was on.
    var nights: (count: Int, line: Int)? {
        let words = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
        for (i, line) in lines.enumerated() {
            if let m = line.firstMatch(of: /(?i)\b(\d{1,2})[\s-]*nights?\b(?!\s+(?:before|prior|charge|fee|in advance))/), let n = Int(m.1), n > 0 { return (n, i) }
            if let m = line.firstMatch(of: /(\d{1,2})\s*泊/), let n = Int(m.1), n > 0 { return (n, i) }
            if let m = line.firstMatch(of: /(?i)\b(one|two|three|four|five|six|seven|eight|nine|ten)[\s-]+nights?\b(?!\s+(?:before|prior|charge|fee|in advance))/), !line.contains(/(?i)charge|fee|deposit|penalty/),
               let n = words.firstIndex(of: m.1.lowercased()) { return (n + 1, i) }
        }
        return nil
    }

    /// The message around a line, short enough for the on-device model.
    func excerpt(around line: Int) -> String {
        let whole = lines.joined(separator: "\n")
        if whole.count <= 1200 { return whole }
        let near = Set(0..<min(3, lines.count)).union(max(0, line - 5)...min(lines.count - 1, line + 5))
        return near.sorted().map { lines[$0].prefix(200) }.joined(separator: "\n")
    }

    /// The start of the message, for deciding what it is.
    var opening: String { String(lines.prefix(25).joined(separator: "\n").prefix(1200)) }
}
