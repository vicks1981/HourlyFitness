import Foundation

struct DailyTrendPoint: Equatable, Identifiable {
    let date: Date
    let reps: Int

    var id: Date { date }
}

enum StreakCalculator {
    /// Filter logs to the requested timeframe window relative to `referenceDate`.
    static func filterLogs(
        _ logs: [WorkoutLog],
        timeframe: Timeframe,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> [WorkoutLog] {
        let startOfToday = calendar.startOfDay(for: referenceDate)
        return logs.filter { log in
            switch timeframe {
            case .today:
                return calendar.isDate(log.timestamp, inSameDayAs: referenceDate)
            case .week:
                guard let sevenDayStart = calendar.date(byAdding: .day, value: -6, to: startOfToday) else {
                    return false
                }
                return log.timestamp >= sevenDayStart && log.timestamp <= referenceDate.addingTimeInterval(86_400)
            case .month:
                guard let thirtyDayStart = calendar.date(byAdding: .day, value: -29, to: startOfToday) else {
                    return false
                }
                return log.timestamp >= thirtyDayStart && log.timestamp <= referenceDate.addingTimeInterval(86_400)
            }
        }
    }

    /// Consecutive active days ending today, or ending yesterday if no sets have been logged yet today.
    static func activeDayStreak(
        timestamps: [Date],
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> Int {
        let activeDays = Set(timestamps.map { calendar.startOfDay(for: $0) })
        guard !activeDays.isEmpty else { return 0 }

        let today = calendar.startOfDay(for: referenceDate)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return 0 }

        var cursor: Date
        if activeDays.contains(today) {
            cursor = today
        } else if activeDays.contains(yesterday) {
            cursor = yesterday
        } else {
            return 0
        }

        var streak = 0
        while activeDays.contains(cursor) {
            streak += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return streak
    }

    /// Aggregate daily rep totals for the Daily Trend chart (7 days for week, 14 days for month).
    static func dailyTrendPoints(
        logs: [WorkoutLog],
        dayCount: Int,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> [DailyTrendPoint] {
        guard dayCount > 0 else { return [] }
        let today = calendar.startOfDay(for: referenceDate)
        var totalsByDay: [Date: Int] = [:]
        for log in logs {
            let day = calendar.startOfDay(for: log.timestamp)
            totalsByDay[day, default: 0] += log.reps
        }

        var points: [DailyTrendPoint] = []
        for offset in stride(from: -(dayCount - 1), through: 0, by: 1) {
            if let day = calendar.date(byAdding: .day, value: offset, to: today) {
                points.append(DailyTrendPoint(date: day, reps: totalsByDay[day, default: 0]))
            }
        }
        return points
    }

    /// Generate RFC-4180 CSV export of workout logs sorted chronologically (newest first).
    static func generateCSV(logs: [WorkoutLog]) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        var rows = ["timestamp,exercise,reps"]
        let sorted = logs.sorted { $0.timestamp > $1.timestamp }
        for log in sorted {
            let escapedExercise = log.exercise.contains(",") || log.exercise.contains("\"")
                ? "\"\(log.exercise.replacingOccurrences(of: "\"", with: "\"\""))\""
                : log.exercise
            rows.append("\(iso.string(from: log.timestamp)),\(escapedExercise),\(log.reps)")
        }
        return rows.joined(separator: "\n") + "\n"
    }

    static func formatHourShort(_ hour: Int) -> String {
        let h = ((hour + 11) % 12) + 1
        let suffix = hour >= 12 ? "PM" : "AM"
        return "\(h) \(suffix)"
    }

    static func formatHourClock(_ hour: Int) -> String {
        let h = ((hour + 11) % 12) + 1
        let suffix = hour >= 12 ? "PM" : "AM"
        return "\(h):00 \(suffix)"
    }
}
