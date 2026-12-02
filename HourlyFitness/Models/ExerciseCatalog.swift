import SwiftUI

enum ExerciseCatalog {
    static let builtIn = ["Pushups", "Squats", "Sit-ups", "Burpees", "Jumping Jacks"]
    static let all = builtIn

    static func allNames(customExercises: [CustomExercise] = []) -> [String] {
        var names = builtIn
        for custom in customExercises {
            let trimmed = custom.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !names.contains(trimmed) {
                names.append(trimmed)
            }
        }
        return names
    }

    static func icon(for exercise: String, customExercises: [CustomExercise] = []) -> String {
        if let custom = customExercises.first(where: { $0.name == exercise }) {
            return custom.iconName
        }
        switch exercise {
        case "Pushups": return "figure.strengthtraining.traditional"
        case "Squats": return "figure.flexibility"
        case "Sit-ups": return "figure.core.training"
        case "Burpees": return "flame.fill"
        case "Jumping Jacks": return "figure.jumprope"
        default: return "figure.mixed.cardio"
        }
    }

    static func color(for exercise: String, customExercises: [CustomExercise] = []) -> Color {
        if let custom = customExercises.first(where: { $0.name == exercise }) {
            return custom.color
        }
        switch exercise {
        case "Pushups": return .blue
        case "Squats": return .green
        case "Sit-ups": return .orange
        case "Burpees": return .purple
        case "Jumping Jacks": return .cyan
        default: return .indigo
        }
    }

    static func color(fromKey key: String) -> Color {
        ExerciseColorOption(rawValue: key)?.color ?? .indigo
    }

    static func unitLabel(for exercise: String, customExercises: [CustomExercise] = []) -> String {
        if let custom = customExercises.first(where: { $0.name == exercise }) {
            return custom.unitLabel
        }
        return "reps"
    }

    static func shortLabel(for exercise: String) -> String {
        switch exercise {
        case "Jumping Jacks": return "J. Jacks"
        default:
            if exercise.count > 10 {
                return String(exercise.prefix(9)) + "…"
            }
            return exercise
        }
    }
}
