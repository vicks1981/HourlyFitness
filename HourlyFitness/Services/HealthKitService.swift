import Foundation
import HealthKit
import SwiftData

/// Pure, unit-testable summary of today's consolidated HourlyFitness workout for Apple Health.
struct DailyHealthWorkoutSummary: Equatable {
    let dayKey: String
    let startDate: Date
    let endDate: Date
    let totalDurationSeconds: TimeInterval
    let totalActiveKilocalories: Double
    let totalReps: Int
    let setCount: Int
    let activityType: HKWorkoutActivityType
    let breakdownText: String

    var durationMinutes: Int {
        max(1, Int((totalDurationSeconds / 60.0).rounded()))
    }

    var formattedSummary: String {
        let cal = Int(totalActiveKilocalories.rounded())
        let setWord = setCount == 1 ? "set" : "sets"
        return "Synced today: \(durationMinutes) min · \(cal) cal (\(setCount) \(setWord))"
    }
}

/// Pure calculation helpers for Apple Health duration, MET-based active calories, and daily consolidation.
enum HealthWorkoutCalculator {
    static let defaultBodyMassKg: Double = 75.0

    static func metValue(for exercise: String) -> Double {
        switch exercise {
        case "Burpees":
            return 8.0
        case "Jumping Jacks":
            return 7.0
        case "Pushups", "Squats", "Lunges":
            return 5.5
        case "Sit-ups":
            return 4.5
        default:
            let lower = exercise.lowercased()
            if lower.contains("burpee") || lower.contains("jump") || lower.contains("sprint") || lower.contains("hiit") || lower.contains("run") {
                return 7.5
            }
            if lower.contains("plank") || lower.contains("stretch") || lower.contains("yoga") || lower.contains("wall sit") {
                return 4.0
            }
            return 5.0
        }
    }

    static func isCardioExercise(_ exercise: String) -> Bool {
        metValue(for: exercise) >= 7.0
    }

    /// Estimates realistic active movement break duration per set (minimum 60 seconds so Apple Health credits Exercise minutes).
    static func estimatedDurationSeconds(reps: Int, unitLabel: String) -> TimeInterval {
        guard reps > 0 else { return 60 }
        if unitLabel.lowercased() == "sec" {
            return TimeInterval(max(60, min(300, reps)))
        }
        return TimeInterval(max(60, min(180, reps * 3)))
    }

    /// Standard MET formula: kcal = MET × bodyMassKg × durationHours
    static func estimatedActiveKilocalories(
        exercise: String,
        reps: Int,
        unitLabel: String,
        bodyMassKg: Double
    ) -> Double {
        let clampedMass = max(35.0, min(200.0, bodyMassKg))
        let durationHours = estimatedDurationSeconds(reps: reps, unitLabel: unitLabel) / 3600.0
        return metValue(for: exercise) * clampedMass * durationHours
    }

    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 2026
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    /// Consolidates all sets logged on `referenceDate` into one clean Apple Health workout.
    static func summarize(
        logs: [WorkoutLog],
        customExercises: [CustomExercise] = [],
        bodyMassKg: Double = defaultBodyMassKg,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> DailyHealthWorkoutSummary? {
        let todaysLogs = logs.filter { calendar.isDate($0.timestamp, inSameDayAs: referenceDate) }
        guard !todaysLogs.isEmpty else { return nil }

        var totalSeconds: TimeInterval = 0
        var totalKcal: Double = 0
        var totalReps = 0
        var cardioSets = 0
        var repsByExercise: [String: Int] = [:]
        var latestTimestamp = todaysLogs[0].timestamp

        for log in todaysLogs {
            let unit = ExerciseCatalog.unitLabel(for: log.exercise, customExercises: customExercises)
            totalSeconds += estimatedDurationSeconds(reps: log.reps, unitLabel: unit)
            totalKcal += estimatedActiveKilocalories(
                exercise: log.exercise,
                reps: log.reps,
                unitLabel: unit,
                bodyMassKg: bodyMassKg
            )
            totalReps += log.reps
            repsByExercise[log.exercise, default: 0] += log.reps
            if isCardioExercise(log.exercise) {
                cardioSets += 1
            }
            if log.timestamp > latestTimestamp {
                latestTimestamp = log.timestamp
            }
        }

        // Clamp duration and endDate cleanly inside today's calendar day so workouts never cross midnight.
        let startOfDay = calendar.startOfDay(for: referenceDate)
        let nextDayStart = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? startOfDay.addingTimeInterval(86_400)
        let maxDayDuration = max(60.0, nextDayStart.timeIntervalSince(startOfDay) - 60.0)
        let clampedDuration = max(60.0, min(totalSeconds, maxDayDuration))

        let earliestValidEnd = startOfDay.addingTimeInterval(clampedDuration)
        let latestValidEnd = nextDayStart.addingTimeInterval(-1)
        let endDate = min(latestValidEnd, max(latestTimestamp, earliestValidEnd))
        let startDate = endDate.addingTimeInterval(-clampedDuration)

        let roundedKcal = max(1.0, (totalKcal * 10.0).rounded() / 10.0)
        let activityType: HKWorkoutActivityType = (cardioSets * 2 > todaysLogs.count)
            ? .mixedCardio
            : .functionalStrengthTraining

        let breakdownText = repsByExercise
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key < rhs.key
            }
            .map { "\($0.key): \($0.value)" }
            .joined(separator: ", ")

        return DailyHealthWorkoutSummary(
            dayKey: dayKey(for: referenceDate, calendar: calendar),
            startDate: startDate,
            endDate: endDate,
            totalDurationSeconds: clampedDuration,
            totalActiveKilocalories: roundedKcal,
            totalReps: totalReps,
            setCount: todaysLogs.count,
            activityType: activityType,
            breakdownText: breakdownText
        )
    }
}

@MainActor
final class HealthKitService: ObservableObject {
    static let shared = HealthKitService()

    @Published var isSyncEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isSyncEnabled, forKey: syncEnabledKey)
        }
    }
    @Published var lastErrorMessage: String?
    @Published var lastSyncSummary: String?
    @Published var isSyncingNow: Bool = false

    private let healthStore = HKHealthStore()
    private let syncEnabledKey = "HourlyFitness.HealthKitSyncEnabled"
    private let dayMetadataKey = "HourlyFitnessDayKey"

    private var isSyncInFlight = false
    private var needsAnotherSync = false

    var isHealthDataAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    private init() {
        isSyncEnabled = UserDefaults.standard.bool(forKey: syncEnabledKey)
    }

    private var workoutType: HKWorkoutType {
        HKObjectType.workoutType()
    }

    private var activeEnergyType: HKQuantityType {
        HKQuantityType(.activeEnergyBurned)
    }

    private var bodyMassType: HKQuantityType {
        HKQuantityType(.bodyMass)
    }

    var needsActiveEnergyPermission: Bool {
        guard isHealthDataAvailable else { return false }
        return healthStore.authorizationStatus(for: activeEnergyType) == .notDetermined
    }

    func requestAuthorization() async -> Bool {
        guard isHealthDataAvailable else {
            lastErrorMessage = "Apple Health is not available on this device."
            return false
        }

        let typesToShare: Set<HKSampleType> = [workoutType, activeEnergyType]
        let typesToRead: Set<HKObjectType> = [workoutType, activeEnergyType, bodyMassType]

        do {
            try await healthStore.requestAuthorization(toShare: typesToShare, read: typesToRead)
            lastErrorMessage = nil
            return true
        } catch {
            lastErrorMessage = error.localizedDescription
            return false
        }
    }

    /// Replaces today's HourlyFitness Apple Health entry with one clean consolidated daily workout
    /// containing cumulative Exercise minutes and MET-estimated Active Calories.
    func syncTodaysWorkout(referenceDate: Date = .now) async {
        guard isSyncEnabled, isHealthDataAvailable else { return }

        if isSyncInFlight {
            needsAnotherSync = true
            return
        }

        isSyncInFlight = true
        isSyncingNow = true
        defer {
            isSyncInFlight = false
            isSyncingNow = false
        }

        repeat {
            needsAnotherSync = false
            await performDailyConsolidationSync(referenceDate: referenceDate)
        } while needsAnotherSync
    }

    private func performDailyConsolidationSync(referenceDate: Date) async {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: referenceDate)
        let nextDayStart = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? startOfDay.addingTimeInterval(86_400)

        let context = SharedDatabase.container.mainContext
        let descriptor = FetchDescriptor<WorkoutLog>(
            predicate: #Predicate<WorkoutLog> { log in
                log.timestamp >= startOfDay && log.timestamp < nextDayStart
            }
        )
        let todaysLogs = (try? context.fetch(descriptor)) ?? []
        let customExercises = NotificationManager.shared.customExercises
        let bodyMassKg = await fetchLatestBodyMassKg() ?? HealthWorkoutCalculator.defaultBodyMassKg

        let summary = HealthWorkoutCalculator.summarize(
            logs: todaysLogs,
            customExercises: customExercises,
            bodyMassKg: bodyMassKg,
            referenceDate: referenceDate,
            calendar: calendar
        )

        do {
            // Remove any prior HourlyFitness workouts and active energy samples for today
            // (also cleans up older per-set micro-workouts so Apple Health stays clutter-free
            // and never double-counts active calories).
            try await deleteTodaysAppOwnedSamples(startOfDay: startOfDay, nextDayStart: nextDayStart)

            guard let summary else {
                lastErrorMessage = nil
                lastSyncSummary = "No sets logged today."
                return
            }

            let config = HKWorkoutConfiguration()
            config.activityType = summary.activityType
            config.locationType = .indoor

            let builder = HKWorkoutBuilder(healthStore: healthStore, configuration: config, device: .local())
            try await builder.beginCollection(at: summary.startDate)
            try await builder.addMetadata([
                HKMetadataKeyWorkoutBrandName: "HourlyFitness",
                HKMetadataKeyIndoorWorkout: true,
                dayMetadataKey: summary.dayKey,
                "HourlyFitnessSetCount": summary.setCount,
                "HourlyFitnessTotalReps": summary.totalReps,
                "HourlyFitnessBreakdown": summary.breakdownText
            ])

            if healthStore.authorizationStatus(for: activeEnergyType) == .sharingAuthorized {
                let energyQuantity = HKQuantity(unit: .kilocalorie(), doubleValue: summary.totalActiveKilocalories)
                let energySample = HKQuantitySample(
                    type: activeEnergyType,
                    quantity: energyQuantity,
                    start: summary.startDate,
                    end: summary.endDate,
                    metadata: [dayMetadataKey: summary.dayKey]
                )
                try await builder.addSamples([energySample])
            }

            try await builder.endCollection(at: summary.endDate)
            _ = try await builder.finishWorkout()

            lastErrorMessage = nil
            lastSyncSummary = summary.formattedSummary
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    private func deleteTodaysAppOwnedSamples(startOfDay: Date, nextDayStart: Date) async throws {
        let sourcePredicate = HKQuery.predicateForObjects(from: HKSource.default())
        let datePredicate = HKQuery.predicateForSamples(withStart: startOfDay, end: nextDayStart, options: .strictEndDate)
        let compound = NSCompoundPredicate(andPredicateWithSubpredicates: [sourcePredicate, datePredicate])

        let existingWorkouts = try await fetchSamples(type: workoutType, predicate: compound)
        if !existingWorkouts.isEmpty {
            try await healthStore.delete(existingWorkouts)
        }

        if healthStore.authorizationStatus(for: activeEnergyType) == .sharingAuthorized {
            let existingEnergy = try await fetchSamples(type: activeEnergyType, predicate: compound)
            if !existingEnergy.isEmpty {
                try await healthStore.delete(existingEnergy)
            }
        }
    }

    private func fetchSamples(type: HKSampleType, predicate: NSPredicate) async throws -> [HKSample] {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: samples ?? [])
                }
            }
            healthStore.execute(query)
        }
    }

    private func fetchLatestBodyMassKg() async -> Double? {
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: bodyMassType,
                predicate: nil,
                limit: 1,
                sortDescriptors: [sort]
            ) { _, samples, _ in
                guard let sample = samples?.first as? HKQuantitySample else {
                    continuation.resume(returning: nil)
                    return
                }
                let kg = sample.quantity.doubleValue(for: .gramUnit(with: .kilo))
                continuation.resume(returning: kg > 0 ? kg : nil)
            }
            healthStore.execute(query)
        }
    }
}
