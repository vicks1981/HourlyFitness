import Foundation
import SwiftData

enum SharedDatabase {
    static let appGroupID = "group.com.hourlyfitness.app"

    /// Shared UserDefaults backed by the App Group when available (enabling future Widget/Watch access),
    /// with safe fallback to `.standard`.
    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    static let container: ModelContainer = {
        makeContainer(inMemory: false)
    }()

    static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        do {
            if inMemory {
                let config = ModelConfiguration(isStoredInMemoryOnly: true)
                return try ModelContainer(for: WorkoutLog.self, configurations: config)
            }
            if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
                let storeURL = groupURL.appendingPathComponent("HourlyFitness.store")
                let config = ModelConfiguration(url: storeURL)
                return try ModelContainer(for: WorkoutLog.self, configurations: config)
            }
            return try ModelContainer(for: WorkoutLog.self)
        } catch {
            fatalError("Failed to initialize SwiftData container: \(error)")
        }
    }
}
