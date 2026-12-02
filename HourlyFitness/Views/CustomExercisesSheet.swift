import SwiftUI

struct CustomExercisesSheet: View {
    @EnvironmentObject private var notifier: NotificationManager
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var selectedIcon = ExerciseIconOption.functional.rawValue
    @State private var selectedColor = ExerciseColorOption.indigo.rawValue
    @State private var unitLabel = "reps"

    private let unitOptions = ["reps", "sec"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Add Custom Exercise") {
                    TextField("e.g., Pull-ups, Plank, Wall Sit", text: $name)
                        .autocorrectionDisabled()

                    Picker("Unit", selection: $unitLabel) {
                        ForEach(unitOptions, id: \.self) { unit in
                            Text(unit == "sec" ? "Seconds" : "Reps").tag(unit)
                        }
                    }
                    .pickerStyle(.segmented)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Icon").font(.caption).foregroundStyle(.secondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(ExerciseIconOption.allCases) { option in
                                    Button {
                                        selectedIcon = option.rawValue
                                    } label: {
                                        Image(systemName: option.rawValue)
                                            .font(.title3)
                                            .frame(width: 40, height: 40)
                                            .background(
                                                selectedIcon == option.rawValue
                                                    ? ExerciseCatalog.color(fromKey: selectedColor).opacity(0.2)
                                                    : Color(.tertiarySystemFill)
                                            )
                                            .foregroundStyle(
                                                selectedIcon == option.rawValue
                                                    ? ExerciseCatalog.color(fromKey: selectedColor)
                                                    : .secondary
                                            )
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Color").font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 10) {
                            ForEach(ExerciseColorOption.allCases) { option in
                                Button {
                                    selectedColor = option.rawValue
                                } label: {
                                    Circle()
                                        .fill(option.color)
                                        .frame(width: 26, height: 26)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(.primary, lineWidth: selectedColor == option.rawValue ? 2.5 : 0)
                                                .padding(-3)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.vertical, 4)

                    Button {
                        let newExercise = CustomExercise(
                            name: name,
                            iconName: selectedIcon,
                            colorKey: selectedColor,
                            unitLabel: unitLabel
                        )
                        notifier.addCustomExercise(newExercise)
                        name = ""
                    } label: {
                        Label("Add Exercise", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Section("Your Custom Exercises (\(notifier.customExercises.count))") {
                    if notifier.customExercises.isEmpty {
                        Text("No custom exercises added yet. Built-in exercises are always available.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(notifier.customExercises) { item in
                            HStack(spacing: 12) {
                                Image(systemName: item.iconName)
                                    .foregroundStyle(item.color)
                                    .frame(width: 24)
                                Text(item.name)
                                    .font(.body.weight(.medium))
                                Spacer()
                                Text(item.unitLabel)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .onDelete { offsets in
                            for idx in offsets {
                                notifier.deleteCustomExercise(id: notifier.customExercises[idx].id)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Custom Exercises")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
