import Foundation

nonisolated enum Format {
    /// "10:50 AM" in the event's own time zone.
    static func time(_ date: Date, in timeZone: TimeZone) -> String {
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// "Thu, Jun 11" in the event's own time zone.
    static func day(_ date: Date, in timeZone: TimeZone) -> String {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// "JST", "CDT" (falls back to GMT offset).
    static func zoneAbbreviation(_ timeZone: TimeZone, at date: Date = .now) -> String {
        let system = timeZone.abbreviation(for: date) ?? timeZone.identifier
        // Foundation only knows a few abbreviations per locale ("GMT+9" for Tokyo in en_US).
        // Travellers expect the local names printed on tickets and boarding passes.
        guard system.hasPrefix("GMT") || system.hasPrefix("UTC") else { return system }
        let dst = timeZone.isDaylightSavingTime(for: date)
        let id = timeZone.identifier
        if let fixed = fixedZoneNames[id] { return fixed }
        if let pair = europeanZones.first(where: { $0.ids.contains(id) }) { return dst ? pair.summer : pair.winter }
        return system
    }

    private static let fixedZoneNames: [String: String] = [
        "Asia/Tokyo": "JST", "Asia/Seoul": "KST", "Asia/Shanghai": "CST", "Asia/Hong_Kong": "HKT",
        "Asia/Taipei": "CST", "Asia/Singapore": "SGT", "Asia/Bangkok": "ICT", "Asia/Kolkata": "IST",
        "Asia/Dubai": "GST", "Asia/Jakarta": "WIB", "Asia/Manila": "PHT", "Africa/Johannesburg": "SAST",
        "Africa/Nairobi": "EAT", "Africa/Dar_es_Salaam": "EAT", "Europe/Istanbul": "TRT", "Europe/Moscow": "MSK",
    ]

    private static let europeanZones: [(ids: Set<String>, winter: String, summer: String)] = [
        (["Europe/London"], "GMT", "BST"),
        (["Europe/Lisbon", "Atlantic/Madeira"], "WET", "WEST"),
        (["Europe/Paris", "Europe/Berlin", "Europe/Madrid", "Europe/Rome", "Europe/Amsterdam", "Europe/Brussels",
          "Europe/Zurich", "Europe/Vienna", "Europe/Prague", "Europe/Copenhagen", "Europe/Stockholm", "Europe/Oslo",
          "Europe/Warsaw", "Europe/Budapest", "Europe/Luxembourg", "Europe/Monaco"], "CET", "CEST"),
        (["Europe/Athens", "Europe/Helsinki", "Europe/Bucharest", "Europe/Sofia", "Europe/Kyiv", "Africa/Cairo"], "EET", "EEST"),
    ]

    /// "13h 35m"
    static func duration(_ interval: TimeInterval) -> String {
        let minutes = Int((interval / 60).rounded())
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m)m" }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    /// Locale-aware road distance (miles in the US, kilometres elsewhere).
    static func distance(km: Double) -> String {
        Measurement(value: km, unit: UnitLength.kilometers)
            .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    static func count(_ n: Int, _ singular: String, _ plural: String? = nil) -> String {
        "\(n) \(n == 1 ? singular : (plural ?? singular + "s"))"
    }

    static func price(_ value: Double, currency: String) -> String {
        guard !currency.isEmpty else { return value.formatted(.number.precision(.fractionLength(0...2))) }
        return value.formatted(.currency(code: currency))
    }

    static func flag(_ countryCode: String) -> String {
        let base: UInt32 = 127397
        return countryCode.uppercased().unicodeScalars.compactMap { UnicodeScalar(base + $0.value) }
            .map(String.init).joined()
    }
}
