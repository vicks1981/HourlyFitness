import SwiftUI
import SwiftData
import Charts
import StoreKit
import UIKit

struct DashboardView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    @EnvironmentObject private var notifier: NotificationManager
    @EnvironmentObject private var store: StoreManager
    @EnvironmentObject private var healthKit: HealthKitService
    @Query(sort: \WorkoutLog.timestamp, order: .reverse) private var allLogs: [WorkoutLog]

    @State private var chartMode: ChartDisplayMode = .byExercise
    @State private var showingCustomLogSheet = false
    @State private var showingSettingsSheet = false
    @State private var showingCustomExercisesSheet = false
    @State private var showingPaywall = false
    @State private var showingShareSheet = false
    @State private var customExercise = "Pushups"
    @State private var customReps = 10

    private let reviewRequestedKey = "HourlyFitness.HasRequestedAppReview.v1"

    private let summaryColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    private var filteredLogs: [WorkoutLog] {
        _ = notifier.lastLoggedChangeToken
        return StreakCalculator.filterLogs(allLogs, timeframe: notifier.selectedTab)
    }

    private var todaysTotalReps: Int {
        _ = notifier.lastLoggedChangeToken
        return StreakCalculator.filterLogs(allLogs, timeframe: .today).reduce(0) { $0 + $1.reps }
    }

    private var timeframeTotalReps: Int {
        filteredLogs.reduce(0) { $0 + $1.reps }
    }

    private var activeDayStreak: Int {
        _ = notifier.lastLoggedChangeToken
        return StreakCalculator.activeDayStreak(timestamps: allLogs.map(\.timestamp))
    }

    private func totalReps(for exercise: String) -> Int {
        filteredLogs
            .filter { $0.exercise == exercise }
            .reduce(0) { $0 + $1.reps }
    }

    private var dailyTrendPoints: [DailyTrendPoint] {
        let dayCount = (notifier.selectedTab == .month) ? 14 : 7
        return StreakCalculator.dailyTrendPoints(logs: filteredLogs, dayCount: dayCount)
    }

    private var csvExportDocument: String {
        StreakCalculator.generateCSV(logs: allLogs)
    }

    private var shareExerciseStats: [ShareExerciseStat] {
        notifier.exercises.compactMap { exercise in
            let reps = totalReps(for: exercise)
            guard reps > 0 else { return nil }
            return ShareExerciseStat(
                id: exercise,
                name: exercise,
                reps: reps,
                icon: ExerciseCatalog.icon(for: exercise, customExercises: notifier.customExercises),
                color: ExerciseCatalog.color(for: exercise, customExercises: notifier.customExercises),
                unitLabel: ExerciseCatalog.unitLabel(for: exercise, customExercises: notifier.customExercises)
            )
        }
        .sorted { $0.reps > $1.reps }
    }

    private func logManualSet(exercise: String, reps: Int) {
        let wasBelowGoal = todaysTotalReps < notifier.dailyGoalReps
        let log = WorkoutLog(exercise: exercise, reps: reps)
        modelContext.insert(log)
        try? modelContext.save()
        notifier.lastLoggedChangeToken = UUID()
        notifier.updateTonightSummaryNotification()

        let nowAtOrAboveGoal = (todaysTotalReps + reps) >= notifier.dailyGoalReps
        if wasBelowGoal && nowAtOrAboveGoal {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }

        Task {
            await healthKit.syncTodaysWorkout()
        }

        maybeRequestAppStoreReview()
    }

    private func maybeRequestAppStoreReview() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: reviewRequestedKey) else { return }
        if activeDayStreak >= 3 || allLogs.count >= 10 {
            defaults.set(true, forKey: reviewRequestedKey)
            requestReview()
        }
    }

    var body: some View {
        NavigationStack {
            List {
                // Notification Permission Warning Banner (if denied in iOS Settings)
                if notifier.authorizationChecked && !notifier.isAuthorized {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Notifications Are Disabled", systemImage: "bell.slash.fill")
                                .font(.headline)
                                .foregroundStyle(.red)
                            Text("Enable notifications in iOS Settings so HourlyFitness can prompt your hourly sets on iPhone and Apple Watch.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            } label: {
                                Text("Open iOS Settings")
                                    .font(.subheadline.bold())
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                // Timeframe Picker + Daily Goal / Streak Card
                Section {
                    VStack(spacing: 12) {
                        Picker("Timeframe", selection: $notifier.selectedTab) {
                            ForEach(Timeframe.allCases) { frame in
                                Text(frame.rawValue).tag(frame)
                            }
                        }
                        .pickerStyle(.segmented)

                        VStack(spacing: 8) {
                            HStack {
                                Label(
                                    "Today's Goal: \(todaysTotalReps) / \(notifier.dailyGoalReps)",
                                    systemImage: todaysTotalReps >= notifier.dailyGoalReps ? "checkmark.seal.fill" : "target"
                                )
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(todaysTotalReps >= notifier.dailyGoalReps ? .green : .primary)

                                Spacer()

                                HStack(spacing: 4) {
                                    Image(systemName: "flame.fill")
                                        .foregroundStyle(activeDayStreak > 0 ? .orange : .secondary)
                                    Text("\(activeDayStreak)d streak")
                                        .font(.caption.bold())
                                        .foregroundStyle(activeDayStreak > 0 ? .orange : .secondary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.orange.opacity(activeDayStreak > 0 ? 0.14 : 0.06))
                                .clipShape(Capsule())
                            }

                            ProgressView(
                                value: min(Double(todaysTotalReps), Double(notifier.dailyGoalReps)),
                                total: Double(max(1, notifier.dailyGoalReps))
                            )
                            .tint(todaysTotalReps >= notifier.dailyGoalReps ? .green : .blue)

                            if todaysTotalReps >= notifier.dailyGoalReps {
                                Button {
                                    showingShareSheet = true
                                } label: {
                                    Label("Goal Met! Share Today's Win", systemImage: "square.and.arrow.up")
                                        .font(.caption.bold())
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.green)
                                .padding(.top, 2)
                            }
                        }
                        .padding(12)
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                // Totals Summary Grid (All Exercises + Highlighted Total Card)
                Section("\(notifier.selectedTab.rawValue) Totals") {
                    LazyVGrid(columns: summaryColumns, spacing: 10) {
                        ForEach(notifier.exercises, id: \.self) { exercise in
                            let count = totalReps(for: exercise)
                            let color = ExerciseCatalog.color(for: exercise, customExercises: notifier.customExercises)
                            let icon = ExerciseCatalog.icon(for: exercise, customExercises: notifier.customExercises)

                            Button {
                                customExercise = exercise
                                customReps = max(5, min(20, (notifier.minReps + notifier.maxReps) / 2))
                                showingCustomLogSheet = true
                            } label: {
                                VStack(spacing: 5) {
                                    HStack(spacing: 4) {
                                        Image(systemName: icon)
                                            .font(.caption2)
                                            .foregroundStyle(color)
                                        Text("\(count)")
                                            .font(.title2.bold())
                                            .foregroundStyle(color)
                                            .monospacedDigit()
                                    }
                                    Text(exercise)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.center)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .padding(.horizontal, 6)
                                .background(Color(.secondarySystemGroupedBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }

                        VStack(spacing: 5) {
                            Text("\(timeframeTotalReps)")
                                .font(.title2.bold())
                                .foregroundStyle(.primary)
                                .monospacedDigit()
                            Text("Total (\(filteredLogs.count) sets)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.blue)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .padding(.horizontal, 6)
                        .background(Color.blue.opacity(0.12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(Color.blue.opacity(0.35), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                // Visual Chart (By Exercise + Daily Trend)
                Section {
                    if notifier.selectedTab != .today {
                        Picker("Chart View", selection: $chartMode) {
                            ForEach(ChartDisplayMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.vertical, 4)
                    }

                    if notifier.selectedTab == .today || chartMode == .byExercise {
                        Chart {
                            ForEach(notifier.exercises, id: \.self) { exercise in
                                let count = totalReps(for: exercise)
                                let color = ExerciseCatalog.color(for: exercise, customExercises: notifier.customExercises)
                                BarMark(
                                    x: .value("Exercise", ExerciseCatalog.shortLabel(for: exercise)),
                                    y: .value("Reps", count)
                                )
                                .foregroundStyle(color.gradient)
                                .cornerRadius(6)
                                .annotation(position: .top) {
                                    Text("\(count)")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                            }
                        }
                        .frame(height: 190)
                        .padding(.vertical, 8)
                    } else {
                        Chart {
                            ForEach(dailyTrendPoints) { item in
                                BarMark(
                                    x: .value("Day", item.date, unit: .day),
                                    y: .value("Reps", item.reps)
                                )
                                .foregroundStyle(Color.blue.gradient)
                                .cornerRadius(4)
                            }
                            RuleMark(y: .value("Daily Goal", notifier.dailyGoalReps))
                                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                                .foregroundStyle(.green)
                                .annotation(position: .top, alignment: .trailing) {
                                    Text("Goal \(notifier.dailyGoalReps)")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.green)
                                }
                        }
                        .frame(height: 190)
                        .padding(.vertical, 8)
                    }
                } header: {
                    Text("Breakdown Chart")
                } footer: {
                    Text("Tap any exercise summary card above to log a custom set.")
                }

                // Notification Exercise Checkboxes + Custom Exercises
                Section {
                    ForEach(notifier.exercises, id: \.self) { exercise in
                        let isSelected = notifier.isExerciseEnabled(exercise)
                        let isLastSelected = isSelected && notifier.enabledExercises.count == 1
                        let color = ExerciseCatalog.color(for: exercise, customExercises: notifier.customExercises)
                        let icon = ExerciseCatalog.icon(for: exercise, customExercises: notifier.customExercises)
                        let unit = ExerciseCatalog.unitLabel(for: exercise, customExercises: notifier.customExercises)

                        Button {
                            notifier.toggleExercise(exercise)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                                    .font(.title3)
                                    .foregroundStyle(isSelected ? .blue : .secondary)

                                Image(systemName: icon)
                                    .font(.subheadline)
                                    .foregroundStyle(color)
                                    .frame(width: 22)

                                Text(exercise)
                                    .foregroundStyle(.primary)

                                Spacer()

                                Text("\(notifier.minReps)–\(notifier.maxReps) \(unit)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isLastSelected)
                        .opacity(isLastSelected ? 0.6 : 1.0)
                    }

                    Button {
                        if store.isProUnlocked {
                            showingCustomExercisesSheet = true
                        } else {
                            showingPaywall = true
                        }
                    } label: {
                        HStack {
                            Label("Add Custom Exercises", systemImage: "plus.square.on.square")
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
                    Text("Notification Exercises (\(notifier.activeExercises.count)/\(notifier.exercises.count))")
                } footer: {
                    Text("Select which exercises are included in your hourly notifications (at least one required).")
                }

                // Upcoming Schedule Status & Quick Actions
                Section {
                    if notifier.pauseRestOfToday {
                        HStack {
                            Label("Paused for Rest of Today", systemImage: "moon.zzz.fill")
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("Resume") {
                                notifier.setPauseRestOfToday(false)
                            }
                            .font(.subheadline.bold())
                        }
                    } else if let next = notifier.nextScheduledPrompt {
                        HStack {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Next: \(next.reps) \(next.exercise)")
                                        .font(.subheadline.weight(.semibold))
                                    Text(
                                        next.fireDate.formatted(date: .omitted, time: .shortened)
                                        + " (\(StreakCalculator.formatHourShort(notifier.startHour))–\(StreakCalculator.formatHourShort(notifier.endHour)))"
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "clock.badge.checkmark")
                                    .foregroundStyle(.blue)
                            }
                            Spacer()
                            Text("\(notifier.pendingPromptCount) queued")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color(.tertiarySystemFill))
                                .clipShape(Capsule())
                        }
                    }

                    Button {
                        customExercise = notifier.activeExercises.first ?? "Pushups"
                        customReps = 10
                        showingCustomLogSheet = true
                    } label: {
                        Label("Log Custom Set…", systemImage: "plus.circle.fill")
                    }

                    Menu {
                        ForEach(notifier.exercises, id: \.self) { exercise in
                            Button("Log 10 \(exercise)") {
                                logManualSet(exercise: exercise, reps: 10)
                            }
                        }
                    } label: {
                        Label("Quick Log 10 Reps", systemImage: "bolt.circle")
                    }

                    Button {
                        showingSettingsSheet = true
                    } label: {
                        Label(
                            "Schedule & Settings (\(notifier.minReps)–\(notifier.maxReps), \(StreakCalculator.formatHourShort(notifier.startHour))–\(StreakCalculator.formatHourShort(notifier.endHour)))",
                            systemImage: "slider.horizontal.3"
                        )
                    }

                    if !allLogs.isEmpty {
                        if store.isProUnlocked {
                            ShareLink(
                                item: csvExportDocument,
                                subject: Text("HourlyFitness Workout History"),
                                message: Text("Exported \(allLogs.count) sets from HourlyFitness.")
                            ) {
                                Label("Export History (CSV)", systemImage: "square.and.arrow.up")
                            }
                        } else {
                            Button {
                                showingPaywall = true
                            } label: {
                                HStack {
                                    Label("Export History (CSV)", systemImage: "square.and.arrow.up")
                                    Spacer()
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
                    }
                } header: {
                    Text("Controls & Schedule")
                }

                // Recent Activity Log
                Section("Recent Sets (\(filteredLogs.count))") {
                    if filteredLogs.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("No sets logged for \(notifier.selectedTab.rawValue.lowercased()).")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                            Text("Tap Done on an hourly alert or tap any exercise card above to log your first set.")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 4)
                    } else {
                        ForEach(filteredLogs) { log in
                            let color = ExerciseCatalog.color(for: log.exercise, customExercises: notifier.customExercises)
                            let icon = ExerciseCatalog.icon(for: log.exercise, customExercises: notifier.customExercises)
                            let unit = ExerciseCatalog.unitLabel(for: log.exercise, customExercises: notifier.customExercises)
                            HStack(spacing: 10) {
                                Image(systemName: icon)
                                    .font(.subheadline)
                                    .foregroundStyle(color)
                                    .frame(width: 22)

                                Text(log.exercise)
                                    .font(.body.weight(.medium))

                                Spacer()

                                Text("\(log.reps) \(unit)")
                                    .foregroundStyle(color)
                                    .bold()
                                    .monospacedDigit()

                                Text(log.timestamp.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 115, alignment: .trailing)
                            }
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                modelContext.delete(filteredLogs[index])
                            }
                            try? modelContext.save()
                            notifier.lastLoggedChangeToken = UUID()
                            notifier.updateTonightSummaryNotification()
                            Task {
                                await healthKit.syncTodaysWorkout()
                            }
                        }
                    }
                }
            }
            .navigationTitle("HourlyFitness")
            .toolbar {
                if !store.isProUnlocked {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            showingPaywall = true
                        } label: {
                            Label("Pro", systemImage: "sparkles")
                                .font(.caption.bold())
                        }
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showingShareSheet = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share Progress Card")

                    Button {
                        showingSettingsSheet = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Schedule & Settings")
                }
            }
            .onAppear {
                notifier.requestAuthorizationAndRefresh()
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    notifier.requestAuthorizationAndRefresh()
                }
            }
            .sheet(isPresented: $showingCustomLogSheet) {
                CustomLogSheet(
                    exercises: notifier.exercises,
                    customExercises: notifier.customExercises,
                    selectedExercise: $customExercise,
                    selectedReps: $customReps
                ) { exercise, reps in
                    logManualSet(exercise: exercise, reps: reps)
                }
                .presentationDetents([.medium])
            }
            .sheet(isPresented: $showingSettingsSheet) {
                ScheduleSettingsSheet()
                    .presentationDetents([.large])
            }
            .sheet(isPresented: $showingCustomExercisesSheet) {
                CustomExercisesSheet()
            }
            .sheet(isPresented: $showingPaywall) {
                PaywallView()
            }
            .sheet(isPresented: $showingShareSheet) {
                ShareSummarySheet(
                    timeframe: notifier.selectedTab,
                    totalReps: timeframeTotalReps,
                    setCount: filteredLogs.count,
                    dailyGoal: notifier.dailyGoalReps,
                    streakDays: activeDayStreak,
                    breakdown: shareExerciseStats
                )
            }
        }
    }
}
