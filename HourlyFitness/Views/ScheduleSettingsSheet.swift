import SwiftUI

struct ScheduleSettingsSheet: View {
    @EnvironmentObject private var notifier: NotificationManager
    @EnvironmentObject private var store: StoreManager
    @EnvironmentObject private var healthKit: HealthKitService
    @Environment(\.dismiss) private var dismiss

    @State private var minReps: Int = 5
    @State private var maxReps: Int = 10
    @State private var startHour: Int = 8
    @State private var endHour: Int = 20
    @State private var dailyGoal: Int = 100
    @State private var selectedWeekdays: Set<Int> = Weekday.allDays
    @State private var showingPaywall = false
    @State private var showingCustomExercises = false
    @State private var showTroubleshooting = false

    private var healthToggleBinding: Binding<Bool> {
        Binding(
            get: { healthKit.isSyncEnabled && store.isProUnlocked },
            set: { newValue in
                guard store.isProUnlocked else {
                    showingPaywall = true
                    return
                }
                if newValue {
                    Task {
                        let granted = await healthKit.requestAuthorization()
                        healthKit.isSyncEnabled = granted
                        if granted {
                            await healthKit.syncTodaysWorkout()
                        }
                    }
                } else {
                    healthKit.isSyncEnabled = false
                }
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                // Hourly Rep Range
                Section {
                    Stepper("Min Reps per Prompt: \(minReps)", value: $minReps, in: 1...40)
                        .onChange(of: minReps) { _, newVal in
                            if maxReps < newVal { maxReps = newVal }
                        }
                    Stepper("Max Reps per Prompt: \(maxReps)", value: $maxReps, in: minReps...50)
                } header: {
                    Text("Hourly Prompt Rep Range")
                } footer: {
                    Text("Each hourly notification randomly picks between \(minReps) and \(maxReps) reps.")
                }

                // Active Hours & Days of Week
                Section {
                    Picker("Start Hour", selection: $startHour) {
                        ForEach(5...18, id: \.self) { h in
                            Text(StreakCalculator.formatHourClock(h)).tag(h)
                        }
                    }
                    .onChange(of: startHour) { _, newStart in
                        if endHour < newStart { endHour = newStart }
                    }

                    Picker("End Hour", selection: $endHour) {
                        ForEach(startHour...22, id: \.self) { h in
                            Text(StreakCalculator.formatHourClock(h)).tag(h)
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Active Days")
                                .font(.subheadline)
                            Spacer()
                            if !store.isProUnlocked {
                                Text("PRO")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.blue.opacity(0.15))
                                    .foregroundStyle(.blue)
                                    .clipShape(Capsule())
                            }
                        }

                        HStack(spacing: 6) {
                            ForEach(Weekday.allCases) { day in
                                let isOn = selectedWeekdays.contains(day.rawValue)
                                Button {
                                    guard store.isProUnlocked else {
                                        showingPaywall = true
                                        return
                                    }
                                    if isOn {
                                        if selectedWeekdays.count > 1 {
                                            selectedWeekdays.remove(day.rawValue)
                                        }
                                    } else {
                                        selectedWeekdays.insert(day.rawValue)
                                    }
                                } label: {
                                    Text(day.shortSymbol)
                                        .font(.caption.bold())
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(isOn ? Color.blue : Color(.tertiarySystemFill))
                                        .foregroundStyle(isOn ? .white : .secondary)
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if store.isProUnlocked {
                            HStack(spacing: 12) {
                                Button("Weekdays (Mon–Fri)") {
                                    selectedWeekdays = Weekday.weekdaysOnly
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.bordered)

                                Button("Every Day") {
                                    selectedWeekdays = Weekday.allDays
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                    .padding(.vertical, 4)

                    Toggle("Pause Prompts for Rest of Today", isOn: Binding(
                        get: { notifier.pauseRestOfToday },
                        set: { notifier.setPauseRestOfToday($0) }
                    ))
                } header: {
                    Text("Active Schedule")
                } footer: {
                    Text("Prompts fire once per hour between :00 and :15 on your active days.")
                }

                // Daily Goal
                Section("Daily Goal") {
                    Stepper("Daily Target: \(dailyGoal) reps", value: $dailyGoal, in: 20...400, step: 10)
                }

                // Pro Integrations (Apple Health & Custom Exercises)
                Section {
                    Toggle(isOn: healthToggleBinding) {
                        HStack {
                            Label("Sync to Apple Health", systemImage: "heart.fill")
                                .foregroundStyle(.primary)
                            if !store.isProUnlocked {
                                Text("PRO")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.blue.opacity(0.15))
                                    .foregroundStyle(.blue)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                    .disabled(!healthKit.isHealthDataAvailable && store.isProUnlocked)

                    if healthKit.isSyncEnabled && store.isProUnlocked {
                        Button {
                            Task {
                                if healthKit.needsActiveEnergyPermission {
                                    _ = await healthKit.requestAuthorization()
                                }
                                await healthKit.syncTodaysWorkout()
                            }
                        } label: {
                            HStack {
                                Label("Sync Today to Apple Health Now", systemImage: "arrow.triangle.2.circlepath.circle")
                                Spacer()
                                if healthKit.isSyncingNow {
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(healthKit.isSyncingNow)
                    }

                    Button {
                        if store.isProUnlocked {
                            showingCustomExercises = true
                        } else {
                            showingPaywall = true
                        }
                    } label: {
                        HStack {
                            Label("Manage Custom Exercises (\(notifier.customExercises.count))", systemImage: "list.bullet.rectangle")
                            Spacer()
                            if !store.isProUnlocked {
                                Text("PRO")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.blue.opacity(0.15))
                                    .foregroundStyle(.blue)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                } header: {
                    Text("Integrations & Customization")
                } footer: {
                    if let err = healthKit.lastErrorMessage {
                        Text(err).foregroundStyle(.red)
                    } else if let summary = healthKit.lastSyncSummary, healthKit.isSyncEnabled && store.isProUnlocked {
                        Text("\(summary). Consolidates today's sets into one daily workout with active calories and exercise minutes.")
                    } else {
                        Text("Consolidates today's completed sets into a single daily workout with active calories and exercise minutes in Apple Health.")
                    }
                }

                // HourlyFitness Pro
                Section("HourlyFitness Pro") {
                    if store.isProUnlocked {
                        Label("HourlyFitness Pro Active", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button {
                            showingPaywall = true
                        } label: {
                            Label("Upgrade to HourlyFitness Pro", systemImage: "sparkles")
                                .fontWeight(.semibold)
                        }
                    }

                    Button("Restore Purchases") {
                        Task { await store.restorePurchases() }
                    }

                    #if DEBUG
                    Toggle("Debug: Preview Pro Unlocked", isOn: $store.debugUnlockPro)
                        .tint(.purple)
                    #endif
                }

                // Troubleshooting (moved cleanly out of main dashboard)
                Section("Troubleshooting") {
                    DisclosureGroup("Notification & Watch Diagnostics", isExpanded: $showTroubleshooting) {
                        Button {
                            notifier.sendFiveSecondTestPrompt()
                        } label: {
                            Label("Send 5-Second Test Alert (Lock Phone for Watch)", systemImage: "applewatch.radiowaves.left.and.right")
                        }

                        if let banner = notifier.testBannerMessage {
                            Text(banner)
                                .font(.caption)
                                .foregroundStyle(.green)
                        }

                        Button {
                            applySettings()
                            notifier.scheduleRollingPrompts(forceReschedule: true)
                            dismiss()
                        } label: {
                            Label("Reshuffle All Upcoming Prompts Now", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                }

                // Privacy & About
                Section("Privacy & Support") {
                    Link(destination: URL(string: "https://github.com/vicks1981/HourlyFitness/blob/main/docs/privacy-policy.md")!) {
                        Label("Privacy Policy (100% On-Device)", systemImage: "hand.raised.fill")
                    }
                }
            }
            .navigationTitle("Schedule & Settings")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                minReps = notifier.minReps
                maxReps = notifier.maxReps
                startHour = notifier.startHour
                endHour = notifier.endHour
                dailyGoal = notifier.dailyGoalReps
                selectedWeekdays = notifier.activeWeekdays
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        applySettings()
                        dismiss()
                    }
                    .bold()
                }
            }
            .sheet(isPresented: $showingPaywall) {
                PaywallView()
            }
            .sheet(isPresented: $showingCustomExercises) {
                CustomExercisesSheet()
            }
        }
    }

    private func applySettings() {
        notifier.updateRepRange(min: minReps, max: maxReps)
        notifier.updateActiveHours(start: startHour, end: endHour)
        notifier.updateDailyGoal(dailyGoal)
        if store.isProUnlocked {
            notifier.updateActiveWeekdays(selectedWeekdays)
        }
    }
}
