import Foundation

struct PlannedPromptSlot: Equatable {
    let identifier: String
    let dateComponents: DateComponents
    let fireDate: Date
    let exercise: String
    let reps: Int
}

/// Pure scheduling logic decoupled from UNUserNotificationCenter for deterministic XCTest coverage.
enum PromptSchedulerLogic {
    static func dateKey(for date: Date, calendar: Calendar = .current) -> String {
        let y = calendar.component(.year, from: date)
        let m = calendar.component(.month, from: date)
        let d = calendar.component(.day, from: date)
        return "\(y)-\(m)-\(d)"
    }

    static func clampedRepRange(min newMin: Int, max newMax: Int) -> (min: Int, max: Int) {
        let clampedMin = Swift.max(1, Swift.min(50, newMin))
        let clampedMax = Swift.max(clampedMin, Swift.min(60, newMax))
        return (clampedMin, clampedMax)
    }

    static func clampedActiveHours(start newStart: Int, end newEnd: Int) -> (start: Int, end: Int) {
        let clampedStart = Swift.max(5, Swift.min(21, newStart))
        let clampedEnd = Swift.max(clampedStart, Swift.min(22, newEnd))
        return (clampedStart, clampedEnd)
    }

    /// Selects a replacement exercise for the "Roll Again" notification action,
    /// guaranteeing a different exercise whenever 2+ exercises are active.
    static func pickExerciseForRollAgain(
        excluding currentExercise: String?,
        activePool: [String],
        picker: ([String]) -> String? = { $0.randomElement() }
    ) -> String {
        let pool = activePool.isEmpty ? ExerciseCatalog.builtIn : activePool
        let alternatives = pool.filter { $0 != currentExercise }
        let candidates = alternatives.isEmpty ? pool : alternatives
        return picker(candidates) ?? "Pushups"
    }

    /// Generates up to `dayCount` rolling days of hourly workout slots, respecting active hours,
    /// active weekdays, pause-for-today, already-scheduled IDs, and already-logged IDs.
    static func planRollingSlots(
        now: Date,
        dayCount: Int = 4,
        startHour: Int,
        endHour: Int,
        minReps: Int,
        maxReps: Int,
        activePool: [String],
        activeWeekdays: Set<Int>,
        pauseRestOfToday: Bool,
        existingIDs: Set<String>,
        loggedIDs: Set<String>,
        calendar: Calendar = .current,
        minuteProvider: () -> Int = { Int.random(in: 0...15) },
        exerciseProvider: ([String]) -> String = { $0.randomElement() ?? "Pushups" },
        repsProvider: (ClosedRange<Int>) -> Int = { Int.random(in: $0) }
    ) -> [PlannedPromptSlot] {
        let pool = activePool.isEmpty ? ExerciseCatalog.builtIn : activePool
        let weekdays = activeWeekdays.isEmpty ? Weekday.allDays : activeWeekdays
        let repBounds = clampedRepRange(min: minReps, max: maxReps)
        let hourBounds = clampedActiveHours(start: startHour, end: endHour)

        var slots: [PlannedPromptSlot] = []

        for dayOffset in 0..<dayCount {
            if dayOffset == 0 && pauseRestOfToday {
                continue
            }
            guard let targetDate = calendar.date(byAdding: .day, value: dayOffset, to: now) else {
                continue
            }
            let weekday = calendar.component(.weekday, from: targetDate)
            if !weekdays.contains(weekday) {
                continue
            }

            let year = calendar.component(.year, from: targetDate)
            let month = calendar.component(.month, from: targetDate)
            let day = calendar.component(.day, from: targetDate)

            for hour in hourBounds.start...hourBounds.end {
                let id = "workout-\(year)-\(month)-\(day)-\(hour)"
                if existingIDs.contains(id) || loggedIDs.contains(id) {
                    continue
                }

                let minute = Swift.max(0, Swift.min(59, minuteProvider()))
                var components = DateComponents()
                components.year = year
                components.month = month
                components.day = day
                components.hour = hour
                components.minute = minute

                guard let fireDate = calendar.date(from: components), fireDate > now else {
                    continue
                }

                let exercise = exerciseProvider(pool)
                let reps = repsProvider(repBounds.min...repBounds.max)
                slots.append(
                    PlannedPromptSlot(
                        identifier: id,
                        dateComponents: components,
                        fireDate: fireDate,
                        exercise: exercise,
                        reps: reps
                    )
                )
            }
        }

        return slots
    }
}
