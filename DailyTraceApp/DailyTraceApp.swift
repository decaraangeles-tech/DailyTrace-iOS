import SwiftUI
import SwiftData

@main
struct DailyTraceApp: App {
    private let sharedModelContainer: ModelContainer

    init() {
        let schema = Schema([
            TrackPointRecord.self,
            StayPointRecord.self,
            SavedPlaceRecord.self,
            DailyStepRecord.self,
        ])

        // Try CloudKit-backed SwiftData first (automatic iCloud sync when signed with Apple Developer Team),
        // and gracefully fall back to local SwiftData store when sideloaded without iCloud entitlement.
        let cloudConfig = ModelConfiguration(
            "DailyTraceStore",
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .automatic
        )
        if let container = try? ModelContainer(for: schema, configurations: [cloudConfig]) {
            self.sharedModelContainer = container
        } else {
            let localConfig = ModelConfiguration(
                "DailyTraceLocalStore",
                schema: schema,
                isStoredInMemoryOnly: false,
                cloudKitDatabase: .none
            )
            do {
                self.sharedModelContainer = try ModelContainer(for: schema, configurations: [localConfig])
            } catch {
                fatalError("Could not initialize DailyTrace ModelContainer: \(error)")
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
        }
        .modelContainer(sharedModelContainer)
    }
}
