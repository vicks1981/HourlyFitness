import Foundation
import HealthKit

@MainActor
final class HealthKitService: ObservableObject {
    static let shared = HealthKitService()

    @Published var isSyncEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isSyncEnabled, forKey: syncEnabledKey)
        }
    }
    @Published var lastErrorMessage: String?

    private let healthStore = HKHealthStore()
    private let syncEnabledKey = "HourlyFitness.HealthKitSyncEnabled"

    var isHealthDataAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    private init() {
        isSyncEnabled = UserDefaults.standard.bool(forKey: syncEnabledKey)
    }

    func requestAuthorization() async -> Bool {
        guard isHealthDataAvailable else {
            lastErrorMessage = "Apple Health is not available on this device."
            return false
        }

        let workoutType = HKObjectType.workoutType()
        let typesToShare: Set<HKSampleType> = [workoutType]
        let typesToRead: Set<HKObjectType> = [workoutType]

        do {
            try await healthStore.requestAuthorization(toShare: typesToShare, read: typesToRead)
            lastErrorMessage = nil
            return true
        } catch {
            lastErrorMessage = error.localizedDescription
            return false
        }
    }

    /// Logs a short micro-workout sample (~45 seconds) to Apple Health when enabled.
    func logMicroWorkout(exercise: String, reps: Int, endDate: Date = .now) async {
        guard isSyncEnabled, isHealthDataAvailable else { return }

        let activityType: HKWorkoutActivityType = {
            switch exercise {
            case "Jumping Jacks", "Burpees":
                return .mixedCardio
            default:
                return .functionalStrengthTraining
            }
        }()

        // Estimate ~3 seconds per rep, clamped between 20s and 3 minutes for micro-sets
        let durationSeconds = TimeInterval(max(20, min(180, reps * 3)))
        let startDate = endDate.addingTimeInterval(-durationSeconds)

        let config = HKWorkoutConfiguration()
        config.activityType = activityType
        config.locationType = .indoor

        let builder = HKWorkoutBuilder(healthStore: healthStore, configuration: config, device: .local())
        do {
            try await builder.beginCollection(at: startDate)
            try await builder.addMetadata([
                "HourlyFitnessExercise": exercise,
                "HourlyFitnessReps": reps
            ])
            try await builder.endCollection(at: endDate)
            _ = try await builder.finishWorkout()
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }
}
