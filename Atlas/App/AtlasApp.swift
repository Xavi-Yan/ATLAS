import SwiftUI
import SwiftData

@main
struct ATLASApp: App {
    private let container: ModelContainer
    @State private var appState: AppState

    init() {
        Self.useSerifTitles()
        let arguments = ProcessInfo.processInfo.arguments
        let inMemory = arguments.contains("-ATLASInMemory")
        var storeError: String?
        let container: ModelContainer
        do {
            container = try ATLASSchema.makeContainer(inMemory: inMemory)
        } catch {
            // Never crash on a damaged store; run in memory and tell the user.
            storeError = "Your saved trips couldn't be opened, so ATLAS is running with temporary storage. (\(error.localizedDescription))"
            container = try! ATLASSchema.makeContainer(inMemory: true)
        }
        let defaults = (inMemory || storeError != nil) ? (UserDefaults(suiteName: "atlas.ephemeral") ?? .standard) : .standard
        if inMemory || storeError != nil { defaults.removeObject(forKey: SampleDataSeeder.defaultsKey) }
        if !arguments.contains("-ATLASNoSampleData") {
            SampleDataSeeder.seedIfNeeded(context: container.mainContext, defaults: defaults)
        }
        self.container = container
        let state = AppState()
        state.storeError = storeError
        _appState = State(initialValue: state)
    }

    /// Titles of sheets and forms match the panel titles.
    private static func useSerifTitles() {
        func serif(_ style: UIFont.TextStyle) -> UIFont {
            let base = UIFont.preferredFont(forTextStyle: style).fontDescriptor
            let bold = base.withDesign(.serif)?.withSymbolicTraits(.traitBold) ?? base
            return UIFont(descriptor: bold, size: 0)
        }
        UINavigationBar.appearance().titleTextAttributes = [.font: serif(.headline)]
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: serif(.largeTitle)]
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(appState)
        }
        .modelContainer(container)
    }
}

/// App-wide navigation and selection state.
@Observable
final class AppState {
    enum TabID: Hashable { case trip, friends, add, footprints }

    var selectedTab: TabID = .trip
    var isCreatingTrip = false
    var storeError: String?
    var today = DayKey.today()
    /// Pages opened inside the Friends and Footprints tabs.
    var friendsPath: [FriendsRoute] = []
    var footprintsPath: [FootprintsRoute] = []

    /// A trip the user picked manually in the Trip tab; persisted across launches.
    var manualTripID: UUID? {
        didSet { UserDefaults.standard.set(manualTripID?.uuidString, forKey: "atlas.manualTripID") }
    }

    init() {
        manualTripID = UserDefaults.standard.string(forKey: "atlas.manualTripID").flatMap(UUID.init(uuidString:))
    }

    func refreshToday() {
        let now = DayKey.today()
        if now != today { today = now }
    }

    /// Shows a trip in the Trip tab (after creation, or from Footprints).
    func show(trip: Trip) {
        manualTripID = trip.id
        selectedTab = .trip
    }
}
