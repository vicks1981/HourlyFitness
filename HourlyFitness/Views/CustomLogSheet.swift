import SwiftUI

struct CustomLogSheet: View {
    let exercises: [String]
    let customExercises: [CustomExercise]
    @Binding var selectedExercise: String
    @Binding var selectedReps: Int
    let onSave: (String, Int) -> Void

    @Environment(\.dismiss) private var dismiss
    private let presetReps = [5, 8, 10, 12, 15, 20, 25, 30]

    private var unitLabel: String {
        ExerciseCatalog.unitLabel(for: selectedExercise, customExercises: customExercises)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Exercise") {
                    Picker("Exercise", selection: $selectedExercise) {
                        ForEach(exercises, id: \.self) { ex in
                            Label(
                                ex,
                                systemImage: ExerciseCatalog.icon(for: ex, customExercises: customExercises)
                            )
                            .tag(ex)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section("Amount") {
                    Stepper(value: $selectedReps, in: 1...200) {
                        HStack {
                            Text("Count")
                            Spacer()
                            Text("\(selectedReps) \(unitLabel)")
                                .font(.title3.bold())
                                .foregroundStyle(.blue)
                                .monospacedDigit()
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(presetReps, id: \.self) { preset in
                                Button {
                                    selectedReps = preset
                                } label: {
                                    Text("\(preset)")
                                        .font(.subheadline.bold())
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(selectedReps == preset ? Color.blue : Color(.tertiarySystemFill))
                                        .foregroundStyle(selectedReps == preset ? .white : .primary)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("Log Set")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Log \(selectedReps)") {
                        onSave(selectedExercise, selectedReps)
                        dismiss()
                    }
                    .bold()
                }
            }
        }
    }
}
