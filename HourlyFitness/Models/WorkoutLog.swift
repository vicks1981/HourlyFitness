import Foundation
import SwiftData

@Model
final class WorkoutLog {
    var id: UUID
    var exercise: String
    var reps: Int
    var timestamp: Date

    init(exercise: String, reps: Int, timestamp: Date = .now) {
        self.id = UUID()
        self.exercise = exercise
        self.reps = reps
        self.timestamp = timestamp
    }
}
