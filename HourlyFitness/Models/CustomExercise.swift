import Foundation
import SwiftUI

struct CustomExercise: Codable, Equatable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var iconName: String
    var colorKey: String
    var unitLabel: String

    init(
        id: UUID = UUID(),
        name: String,
        iconName: String = "figure.strengthtraining.functional",
        colorKey: String = "indigo",
        unitLabel: String = "reps"
    ) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.iconName = iconName
        self.colorKey = colorKey
        self.unitLabel = unitLabel
    }

    var color: Color {
        ExerciseCatalog.color(fromKey: colorKey)
    }
}

enum ExerciseColorOption: String, CaseIterable, Identifiable {
    case blue, green, orange, purple, cyan, indigo, pink, teal, red

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .blue: return .blue
        case .green: return .green
        case .orange: return .orange
        case .purple: return .purple
        case .cyan: return .cyan
        case .indigo: return .indigo
        case .pink: return .pink
        case .teal: return .teal
        case .red: return .red
        }
    }
}

enum ExerciseIconOption: String, CaseIterable, Identifiable {
    case functional = "figure.strengthtraining.functional"
    case traditional = "figure.strengthtraining.traditional"
    case core = "figure.core.training"
    case flexibility = "figure.flexibility"
    case cardio = "figure.mixed.cardio"
    case jumprope = "figure.jumprope"
    case flame = "flame.fill"
    case bolt = "bolt.heart.fill"
    case timer = "timer"

    var id: String { rawValue }
}
