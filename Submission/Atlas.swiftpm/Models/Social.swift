import Foundation
import SwiftData

/// A friend profile. In the Challenge build these are local fictional sample profiles.
@Model
final class FriendProfile {
    @Attribute(.unique) var id: UUID = UUID()
    var name: String = ""
    var handle: String = ""
    var homeCity: String = ""
    var colorIndex: Int = 0
    var isSample: Bool = false
    var sampleKey: String?
    var createdAt: Date = Date()

    /// Trips this friend shared with the user.
    @Relationship(deleteRule: .cascade, inverse: \Trip.owner) var trips: [Trip] = []
    /// The user's trips this friend has been invited to.
    @Relationship(deleteRule: .cascade, inverse: \TripParticipant.friend) var participations: [TripParticipant] = []

    init(name: String, handle: String, homeCity: String, colorIndex: Int) {
        self.id = UUID()
        self.name = name
        self.handle = handle
        self.homeCity = homeCity
        self.colorIndex = colorIndex
        self.createdAt = .now
    }

    var initials: String {
        name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined()
    }

    var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }
}

/// Links one of the user's trips with a friend and records exactly what is shared.
@Model
final class TripParticipant {
    @Attribute(.unique) var id: UUID = UUID()
    var trip: Trip?
    var friend: FriendProfile?
    var permissionsData: Data = Data()
    var addedAt: Date = Date()

    init(friend: FriendProfile, permissions: SharingPermissions) {
        self.id = UUID()
        self.friend = friend
        self.permissionsData = JSONCoding.encode(permissions)
        self.addedAt = .now
    }

    var permissions: SharingPermissions {
        get { JSONCoding.decode(SharingPermissions.self, from: permissionsData) ?? .none }
        set { permissionsData = JSONCoding.encode(newValue) }
    }
}

enum AtlasSchema {
    static let models: [any PersistentModel.Type] = [
        Trip.self, Place.self, Journey.self, Stay.self, Visit.self, DiningVisit.self,
        Memory.self, MediaAsset.self, FriendProfile.self, TripParticipant.self,
    ]

    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(models)
        // This is the name of the file holding saved trips, never shown. Renaming it, even to change
        // its capitals, would make an iPhone start again with an empty file.
        let configuration = ModelConfiguration("ATLAS", schema: schema, isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: schema, configurations: configuration)
    }
}
