import XCTest
import SwiftData
import HealthKit
@testable import HourlyFitness

final class HourlyFitnessTests: XCTestCase {
    private var fixedCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int = 9, minute: Int = 0) -> Date {
        let comps = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        return fixedCalendar.date(from: comps)!
    }

    // MARK: - StreakCalculator Tests

    func testActiveDayStreakCountsConsecutiveDaysIncludingToday() {
        let now = makeDate(year: 2026, month: 12, day: 10, hour: 15)
        let timestamps = [
            makeDate(year: 2026, month: 12, day: 10, hour: 9),
            makeDate(year: 2026, month: 12, day: 10, hour: 11),
            makeDate(year: 2026, month: 12, day: 9, hour: 10),
            makeDate(year: 2026, month: 12, day: 8, hour: 14),
            makeDate(year: 2026, month: 12, day: 6, hour: 10) // gap on Dec 7
        ]

        let streak = StreakCalculator.activeDayStreak(
            timestamps: timestamps,
            referenceDate: now,
            calendar: fixedCalendar
        )
        XCTAssertEqual(streak, 3)
    }

    func testActiveDayStreakContinuesFromYesterdayIfNothingLoggedToday() {
        let now = makeDate(year: 2026, month: 12, day: 10, hour: 8)
        let timestamps = [
            makeDate(year: 2026, month: 12, day: 9, hour: 18),
            makeDate(year: 2026, month: 12, day: 8, hour: 12)
        ]

        let streak = StreakCalculator.activeDayStreak(
            timestamps: timestamps,
            referenceDate: now,
            calendar: fixedCalendar
        )
        XCTAssertEqual(streak, 2)
    }

    func testActiveDayStreakResetsWhenYesterdayAndTodayMissed() {
        let now = makeDate(year: 2026, month: 12, day: 10, hour: 12)
        let timestamps = [makeDate(year: 2026, month: 12, day: 8, hour: 12)]

        let streak = StreakCalculator.activeDayStreak(
            timestamps: timestamps,
            referenceDate: now,
            calendar: fixedCalendar
        )
        XCTAssertEqual(streak, 0)
    }

    func testFilterLogsAndCSVExport() {
        let now = makeDate(year: 2026, month: 12, day: 10, hour: 15)
        let todayLog = WorkoutLog(exercise: "Pushups", reps: 10, timestamp: makeDate(year: 2026, month: 12, day: 10, hour: 10))
        let weekLog = WorkoutLog(exercise: "Squats", reps: 8, timestamp: makeDate(year: 2026, month: 12, day: 5, hour: 10))
        let monthLog = WorkoutLog(exercise: "Burpees", reps: 6, timestamp: makeDate(year: 2026, month: 11, day: 20, hour: 10))
        let oldLog = WorkoutLog(exercise: "Sit-ups", reps: 12, timestamp: makeDate(year: 2026, month: 10, day: 1, hour: 10))

        let all = [todayLog, weekLog, monthLog, oldLog]
        XCTAssertEqual(StreakCalculator.filterLogs(all, timeframe: .today, referenceDate: now, calendar: fixedCalendar).count, 1)
        XCTAssertEqual(StreakCalculator.filterLogs(all, timeframe: .week, referenceDate: now, calendar: fixedCalendar).count, 2)
        XCTAssertEqual(StreakCalculator.filterLogs(all, timeframe: .month, referenceDate: now, calendar: fixedCalendar).count, 3)

        let csv = StreakCalculator.generateCSV(logs: [todayLog, weekLog])
        XCTAssertTrue(csv.hasPrefix("timestamp,exercise,reps\n"))
        XCTAssertTrue(csv.contains(",Pushups,10"))
        XCTAssertTrue(csv.contains(",Squats,8"))
    }

    // MARK: - PromptSchedulerLogic Tests

    func testRollAgainExcludesCurrentExerciseWhenMultipleActive() {
        let pool = ["Pushups", "Squats", "Burpees"]
        for _ in 0..<25 {
            let next = PromptSchedulerLogic.pickExerciseForRollAgain(excluding: "Pushups", activePool: pool)
            XCTAssertNotEqual(next, "Pushups")
            XCTAssertTrue(pool.contains(next))
        }
    }

    func testRollAgainFallsBackWhenOnlyOneExerciseEnabled() {
        let next = PromptSchedulerLogic.pickExerciseForRollAgain(excluding: "Pushups", activePool: ["Pushups"])
        XCTAssertEqual(next, "Pushups")
    }

    func testPlanRollingSlotsRespectsWeekdaysPauseAndLoggedIDs() {
        // 2026-12-04 is a Friday (weekday 6) -> +1 Sat (7), +2 Sun (1), +3 Mon (2)
        let fridayMorning = makeDate(year: 2026, month: 12, day: 4, hour: 7, minute: 30)

        let slots = PromptSchedulerLogic.planRollingSlots(
            now: fridayMorning,
            dayCount: 4,
            startHour: 8,
            endHour: 10,
            minReps: 5,
            maxReps: 10,
            activePool: ["Pushups", "Squats"],
            activeWeekdays: Weekday.weekdaysOnly, // skips Sat & Sun
            pauseRestOfToday: false,
            existingIDs: ["workout-2026-12-4-8"],
            loggedIDs: ["workout-2026-12-4-9"],
            calendar: fixedCalendar,
            minuteProvider: { 5 },
            exerciseProvider: { $0[0] },
            repsProvider: { $0.lowerBound }
        )

        // Friday has only hour 10 left (8 existing, 9 logged); Sat/Sun skipped; Monday has hours 8, 9, 10
        XCTAssertEqual(
            slots.map(\.identifier),
            [
                "workout-2026-12-4-10",
                "workout-2026-12-7-8",
                "workout-2026-12-7-9",
                "workout-2026-12-7-10"
            ]
        )
        XCTAssertTrue(slots.allSatisfy { $0.reps == 5 && $0.exercise == "Pushups" })
    }

    func testPlanRollingSlotsSkipsTodayWhenPaused() {
        let fridayMorning = makeDate(year: 2026, month: 12, day: 4, hour: 7, minute: 30)
        let slots = PromptSchedulerLogic.planRollingSlots(
            now: fridayMorning,
            dayCount: 2,
            startHour: 8,
            endHour: 9,
            minReps: 6,
            maxReps: 12,
            activePool: ["Squats"],
            activeWeekdays: Weekday.allDays,
            pauseRestOfToday: true,
            existingIDs: [],
            loggedIDs: [],
            calendar: fixedCalendar,
            minuteProvider: { 10 },
            exerciseProvider: { $0[0] },
            repsProvider: { $0.upperBound }
        )

        XCTAssertEqual(slots.map(\.identifier), ["workout-2026-12-5-8", "workout-2026-12-5-9"])
        XCTAssertTrue(slots.allSatisfy { $0.reps == 12 })
    }

    // MARK: - Custom Exercises & SwiftData Tests

    func testExerciseCatalogMergesCustomExercisesWithoutDuplicates() {
        let custom = [
            CustomExercise(name: "Pull-ups", iconName: "flame.fill", colorKey: "pink", unitLabel: "reps"),
            CustomExercise(name: "Plank", iconName: "timer", colorKey: "teal", unitLabel: "sec"),
            CustomExercise(name: "Pushups", iconName: "timer", colorKey: "red", unitLabel: "reps") // duplicate ignored
        ]

        let names = ExerciseCatalog.allNames(customExercises: custom)
        XCTAssertEqual(names.count, 7)
        XCTAssertEqual(ExerciseCatalog.unitLabel(for: "Plank", customExercises: custom), "sec")
        XCTAssertEqual(ExerciseCatalog.icon(for: "Pull-ups", customExercises: custom), "flame.fill")
    }

    @MainActor
    func testInMemorySwiftDataPersistence() throws {
        let container = SharedDatabase.makeContainer(inMemory: true)
        let context = container.mainContext

        context.insert(WorkoutLog(exercise: "Pushups", reps: 10))
        context.insert(WorkoutLog(exercise: "Squats", reps: 8))
        try context.save()

        let fetched = try context.fetch(FetchDescriptor<WorkoutLog>())
        XCTAssertEqual(fetched.count, 2)
        XCTAssertEqual(fetched.reduce(0) { $0 + $1.reps }, 18)
    }

    // MARK: - HealthWorkoutCalculator Tests

    func testDailyConsolidatedWorkoutComputesDurationCaloriesAndBreakdown() {
        let day = makeDate(year: 2026, month: 12, day: 10, hour: 15)
        let logs = [
            WorkoutLog(exercise: "Pushups", reps: 10, timestamp: makeDate(year: 2026, month: 12, day: 10, hour: 9)),
            WorkoutLog(exercise: "Squats", reps: 15, timestamp: makeDate(year: 2026, month: 12, day: 10, hour: 11)),
            WorkoutLog(exercise: "Burpees", reps: 10, timestamp: makeDate(year: 2026, month: 12, day: 10, hour: 14)),
            WorkoutLog(exercise: "Pushups", reps: 12, timestamp: makeDate(year: 2026, month: 12, day: 9, hour: 10)) // yesterday ignored
        ]

        let summary = HealthWorkoutCalculator.summarize(
            logs: logs,
            customExercises: [],
            bodyMassKg: 80.0,
            referenceDate: day,
            calendar: fixedCalendar
        )

        XCTAssertNotNil(summary)
        XCTAssertEqual(summary?.dayKey, "2026-12-10")
        XCTAssertEqual(summary?.setCount, 3)
        XCTAssertEqual(summary?.totalReps, 35)
        XCTAssertEqual(summary?.durationMinutes, 3)
        XCTAssertEqual(summary?.activityType, .functionalStrengthTraining)
        XCTAssertEqual(summary?.breakdownText, "Squats: 15, Burpees: 10, Pushups: 10")
        // (5.5 + 5.5 + 8.0) * 80 * (60/3600) = 19 * 80 / 60 = 25.33 -> 25.3 kcal
        XCTAssertEqual(summary?.totalActiveKilocalories ?? 0, 25.3, accuracy: 0.1)
    }

    func testDailyConsolidatedWorkoutSelectsMixedCardioWhenCardioMajority() {
        let day = makeDate(year: 2026, month: 12, day: 10, hour: 12)
        let logs = [
            WorkoutLog(exercise: "Burpees", reps: 10, timestamp: makeDate(year: 2026, month: 12, day: 10, hour: 9)),
            WorkoutLog(exercise: "Jumping Jacks", reps: 30, timestamp: makeDate(year: 2026, month: 12, day: 10, hour: 10)),
            WorkoutLog(exercise: "Pushups", reps: 10, timestamp: makeDate(year: 2026, month: 12, day: 10, hour: 11))
        ]

        let summary = HealthWorkoutCalculator.summarize(
            logs: logs,
            customExercises: [],
            bodyMassKg: 75.0,
            referenceDate: day,
            calendar: fixedCalendar
        )

        XCTAssertEqual(summary?.activityType, .mixedCardio)
        // 60s + 90s + 60s = 210s -> 4 min rounded
        XCTAssertEqual(summary?.totalDurationSeconds, 210)
    }

    func testDailyConsolidatedWorkoutReturnsNilWhenNoLogsTodayAndClampsMidnight() {
        let day = makeDate(year: 2026, month: 12, day: 10, hour: 0, minute: 0)
        XCTAssertNil(HealthWorkoutCalculator.summarize(logs: [], referenceDate: day, calendar: fixedCalendar))

        // Set logged 10 seconds after midnight must stay strictly inside Dec 10
        let earlyLog = WorkoutLog(exercise: "Pushups", reps: 10, timestamp: day.addingTimeInterval(10))
        let summary = HealthWorkoutCalculator.summarize(
            logs: [earlyLog],
            referenceDate: day,
            calendar: fixedCalendar
        )
        XCTAssertNotNil(summary)
        XCTAssertTrue(fixedCalendar.isDate(summary!.startDate, inSameDayAs: day))
        XCTAssertTrue(fixedCalendar.isDate(summary!.endDate, inSameDayAs: day))
        XCTAssertEqual(summary!.endDate.timeIntervalSince(summary!.startDate), 60, accuracy: 0.001)
    }
}
