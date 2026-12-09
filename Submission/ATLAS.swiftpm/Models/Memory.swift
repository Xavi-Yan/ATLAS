import Foundation
import SwiftData

/// A travel memory attached to a trip and optionally to one of its records.
@Model
final class Memory {
    @Attribute(.unique) var id: UUID = UUID()
    var title: String = ""
    var text: String = ""
    var dayKey: String = ""
    var isFavorite: Bool = false
    var locationName: String?
    var latitude: Double?
    var longitude: Double?
    var createdAt: Date = Date()

    var trip: Trip?
    var journey: Journey?
    var stay: Stay?
    var visit: Visit?
    var diningVisit: DiningVisit?

    @Relationship(deleteRule: .cascade, inverse: \MediaAsset.memory) var media: [MediaAsset] = []

    init(title: String, text: String, day: DayKey) {
        self.id = UUID()
        self.title = title
        self.text = text
        self.dayKey = day.string
        self.createdAt = .now
    }
}

extension Memory {
    var day: DayKey {
        get { DayKey(dayKey) ?? DayKey.today() }
        set { dayKey = newValue.string }
    }

    var sortedMedia: [MediaAsset] { media.sorted { $0.createdAt < $1.createdAt } }

    /// Name of the record this memory is attached to.
    var contextTitle: String? {
        journey?.title ?? stay?.name ?? visit?.name ?? diningVisit?.name
    }
}

nonisolated enum MediaKind: String, Codable, Sendable {
    /// Procedurally drawn sample artwork shipped with the app (no image files needed).
    case artwork
    /// A photo the user imported with PhotosPicker, stored as JPEG data.
    case photo
}

@Model
final class MediaAsset {
    @Attribute(.unique) var id: UUID = UUID()
    var kindRaw: String = MediaKind.photo.rawValue
    var artworkKey: String?
    @Attribute(.externalStorage) var imageData: Data?
    var caption: String = ""
    var createdAt: Date = Date()
    var memory: Memory?

    init(kind: MediaKind, artworkKey: String? = nil, imageData: Data? = nil, caption: String = "") {
        self.id = UUID()
        self.kindRaw = kind.rawValue
        self.artworkKey = artworkKey
        self.imageData = imageData
        self.caption = caption
        self.createdAt = .now
    }

    var kind: MediaKind { MediaKind(rawValue: kindRaw) ?? .photo }
}
